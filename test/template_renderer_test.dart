import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/services/template_renderer.dart';

/// Tests for filling reminder templates with a customer's details.
void main() {
  const String friendly =
      'Assalam o Alaikum {name}, {shop_name} par aap ka baqaya Rs {amount} '
      'hai. Meharbani karke {due_date} tak ada kar dein. {payment_info}. '
      'Shukriya!';

  test('fills every placeholder', () {
    final String text = renderTemplate(
      friendly,
      reminderValues(
        name: 'Ali',
        shopName: 'Kohasar Mart',
        paymentInfo: 'Easypaisa 0345 1234567',
        amountPaisa: 1240000,
        dueDate: DateTime(2026, 12, 22),
      ),
    );
    expect(
      text,
      'Assalam o Alaikum Ali, Kohasar Mart par aap ka baqaya Rs 12,400 hai. '
      'Meharbani karke 22 Dec 2026 tak ada kar dein. Easypaisa 0345 1234567. '
      'Shukriya!',
    );
  });

  test('an empty value is removed with its full stop', () {
    final String text = renderTemplate(
      friendly,
      reminderValues(
        name: 'Ali',
        shopName: 'Kohasar Mart',
        amountPaisa: 50000,
        dueDate: DateTime(2026, 12, 22),
      ),
    );
    expect(text, endsWith('tak ada kar dein. Shukriya!'));
    expect(text, isNot(contains('{')));
  });

  test('the Urdu full stop is removed too', () {
    expect(
      renderTemplate('{payment_info}۔ شکریہ', {'payment_info': ''}),
      'شکریہ',
    );
  });

  test('unknown placeholders stay, so typos are easy to spot', () {
    expect(renderTemplate('Hi {nmae}', {'name': 'Ali'}), 'Hi {nmae}');
  });

  test('days overdue and an amount without "Rs"', () {
    final values = reminderValues(
      name: 'Ali',
      shopName: 'Shop',
      amountPaisa: 840000,
      daysOverdue: 74,
    );
    expect(values['amount'], '8,400');
    expect(values['days_overdue'], '74');
    expect(values['due_date'], '');
  });
}
