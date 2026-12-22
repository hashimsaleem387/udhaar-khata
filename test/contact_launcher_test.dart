import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/date_format.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/services/contact_launcher.dart';

/// Tests for the Call / SMS links, avatar initials and time helpers.
void main() {
  group('call and SMS links', () {
    test('call link uses the full +92 number', () {
      expect(
        ContactLauncher.callLink('0300-1234567').toString(),
        'tel:+923001234567',
      );
    });

    test('SMS link carries the message, spaces as %20', () {
      final Uri link = ContactLauncher.smsLink(
        '+923001234567',
        'Assalam o Alaikum Ali, Rs 1,240 & thanks',
      )!;
      expect(
        link.toString(),
        'sms:+923001234567?body=Assalam%20o%20Alaikum%20Ali%2C%20Rs%201%2C240'
        '%20%26%20thanks',
      );
    });

    test('a bad number gives no link', () {
      expect(ContactLauncher.callLink('12'), isNull);
      expect(ContactLauncher.smsLink('abc', 'hi'), isNull);
    });
  });

  group('initials', () {
    Customer named(String name) =>
        Customer(name: name, createdAt: DateTime(2026, 1, 1));

    test('first letters of the first and last word', () {
      expect(named('Zahid Khan').initials, 'ZK');
      expect(named('muhammad ali raza').initials, 'MR');
      expect(named('  Ali  ').initials, 'A');
      expect(named('زاہد خان').initials, 'زخ');
      expect(named('').initials, '?');
    });

    test('brackets, numbers and emoji are skipped', () {
      expect(
        named('Muhammad Abdul Rehman Qureshi (Rickshaw Wala, Gali 4)').initials,
        'MQ',
      );
      expect(named('Ali Khan 2').initials, 'AK');
      expect(named('Ali 🛺 Bhai').initials, 'AB');
      expect(named('(Rickshaw Wala)').initials, 'RW');
      expect(named('1234').initials, '?');
    });
  });

  group('time helpers', () {
    test('formatTime', () {
      expect(formatTime(DateTime(2026, 12, 19, 0, 5)), '12:05 AM');
      expect(formatTime(DateTime(2026, 12, 19, 15, 30)), '3:30 PM');
    });

    test('exactly midday means "time unknown"', () {
      expect(isUnknownTime(DateTime(2026, 12, 2, 12)), isTrue);
      expect(isUnknownTime(DateTime(2026, 12, 2, 12, 0, 1)), isFalse);
      expect(isUnknownTime(DateTime(2026, 12, 2, 9)), isFalse);
    });
  });
}
