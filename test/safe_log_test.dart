import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/safe_log.dart';
import 'package:udhaar_khata/services/contact_launcher.dart';
import 'package:udhaar_khata/services/whatsapp_service.dart';

/// The log can be read by anyone with the phone and a cable: it must say
/// what went wrong, but never who the customer is or what they owe.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('links, numbers, emails and quoted values are cut out', () {
    final String text = describeError(
      PlatformException(
        code: 'ACTIVITY_NOT_FOUND',
        message:
            'No app for https://wa.me/923001234567?text=Zahid%20owes and '
            'sms:+923001234567?body=Rs%205000 or +92 300 1234567, '
            '0300-1234567, zahid@example.com, "Zahid Khan"',
      ),
    );
    expect(text, contains('ACTIVITY_NOT_FOUND'), reason: 'the real error');
    for (final String private in ['1234567', '5000', 'ahid', 'example.com']) {
      expect(text, isNot(contains(private)));
    }
  });

  test('error codes and small numbers stay readable', () {
    expect(
      describeError(Exception('timeout after 15 s, code 2067')),
      contains('timeout after 15 s, code 2067'),
    );
  });

  test('a call, SMS or WhatsApp that fails: false, and nothing private '
      'in the log', () async {
    final List<String> log = [];
    final DebugPrintCallback old = debugPrint;
    debugPrint = (String? text, {int? wrapWidth}) => log.add(text ?? '');
    addTearDown(() => debugPrint = old);
    // No phone here, so opening another app throws.
    expect(await ContactLauncher.call('03001234567'), isFalse);
    expect(await ContactLauncher.sms('03001234567', 'Zahid Rs 5000'), isFalse);
    expect(
      await WhatsAppService.openReminder(
        phone: '03001234567',
        message: 'Zahid Rs 5000',
      ),
      isFalse,
    );
    expect(log.where((l) => l.startsWith('ERROR in')), hasLength(3));
    expect(log.join(), isNot(contains('1234567')));
    expect(log.join(), isNot(contains('Zahid')));
  });
}
