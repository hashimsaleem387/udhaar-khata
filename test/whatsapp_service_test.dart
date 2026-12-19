import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/pakistani_phone.dart';
import 'package:udhaar_khata/services/whatsapp_service.dart';

/// Tests for the WhatsApp reminder: phone format, message and link.
/// (Actually opening WhatsApp needs a phone, so it is not tested here.)
void main() {
  test('phone becomes international format for WhatsApp', () {
    expect(PakistaniPhone.toInternational('0300-1234567'), '923001234567');
    expect(PakistaniPhone.toInternational('03451234567'), '923451234567');
    expect(PakistaniPhone.toInternational('+92 300 1234567'), '923001234567');
    expect(PakistaniPhone.toInternational('12345'), isNull);
  });

  test('reminder message has the name, shop and balance', () {
    final String message = WhatsAppService.reminderMessage(
      name: 'Zahid Khan',
      balanceText: 'Rs 12400',
      shopName: 'Kohasar Mart',
    );
    expect(
      message,
      'Assalam o Alaikum Zahid Khan, your udhaar balance at Kohasar Mart '
      'is Rs 12400. Shukriya!',
    );
  });

  test('wa.me link has the number and the message made link-safe', () {
    final Uri? link = WhatsAppService.reminderLink(
      phone: '0300-1234567',
      message: 'Hi Ali, Rs 500!',
    );
    expect(
      link.toString(),
      'https://wa.me/923001234567?text=Hi%20Ali%2C%20Rs%20500!',
    );
    // Reading the text back gives the original message.
    expect(link!.queryParameters['text'], 'Hi Ali, Rs 500!');
  });

  test('no link for a bad number', () {
    expect(WhatsAppService.reminderLink(phone: '123', message: 'Hi'), isNull);
  });
}
