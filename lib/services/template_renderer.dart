import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';

// Fills a reminder template like "Assalam o Alaikum {name}, ... Rs {amount}"
// with one customer's details.

/// Replaces every {placeholder} with its value.
///
/// A placeholder with an EMPTY value is removed together with the full
/// stop right after it, so "by 20 Dec. {payment_info}. Thank you!" becomes
/// "by 20 Dec. Thank you!" when no payment info is set.
/// Unknown placeholders are left as they are, so a typo is easy to spot.
String renderTemplate(String body, Map<String, String> values) {
  String text = body;
  values.forEach((key, value) {
    if (value.trim().isEmpty) {
      // `.` is the English full stop, `۔` the Urdu one.
      text = text.replaceAll(RegExp('\\{$key\\}[.۔]?\\s*'), '');
    } else {
      text = text.replaceAll('{$key}', value);
    }
  });
  // Tidy up double spaces left behind.
  return text.replaceAll(RegExp(r' {2,}'), ' ').trim();
}

/// Every placeholder a template can use, with a short explanation
/// (shown in the template editor).
const Map<String, String> templatePlaceholders = {
  'name': 'Customer name',
  'amount': 'Balance, e.g. 12,400 (write "Rs {amount}")',
  'due_date': 'Due date',
  'days_overdue': 'Days past the due date',
  'shop_name': 'Your shop name',
  'shop_phone': 'Your shop phone',
  'payment_info': 'Your Easypaisa/JazzCash details',
  'last_payment_date': 'When they last paid',
};

/// The values for the standard placeholders.
Map<String, String> reminderValues({
  required String name,
  required String shopName,
  String shopPhone = '',
  String paymentInfo = '',
  required int amountPaisa,
  DateTime? dueDate,
  int daysOverdue = 0,
  DateTime? lastPaymentDate,
}) {
  return {
    'name': name,
    'shop_name': shopName,
    'shop_phone': shopPhone,
    'payment_info': paymentInfo,
    'amount': formatAmountNumber(amountPaisa),
    'due_date': dueDate == null ? '' : formatDate(dueDate),
    'days_overdue': '$daysOverdue',
    'last_payment_date': lastPaymentDate == null
        ? ''
        : formatDate(lastPaymentDate),
  };
}
