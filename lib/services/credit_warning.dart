import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/customer.dart';

/// The warning shown before giving more udhaar to a risky customer, or
/// null when there is nothing to warn about. It never blocks: the screen
/// offers "Save anyway" and "Cancel".
///
/// Example: "Is customer ne 3 waday tode hain. Current due Rs 8,400 ·
/// 74 din purana."
String? creditWarningFor(
  Customer customer, {
  required int newAmountPaisa,
  required int brokenPromises,
  required DateTime now,
}) {
  final int? limit = customer.creditLimitPaisa;
  final int newTotal = customer.balancePaisa + newAmountPaisa;
  final bool overLimit = limit != null && newTotal > limit;
  if (brokenPromises == 0 && !overLimit) return null;

  final List<String> lines = [];
  if (brokenPromises > 0) {
    lines.add(
      brokenPromises == 1
          ? 'Is customer ne 1 wada toda hai.'
          : 'Is customer ne $brokenPromises waday tode hain.',
    );
  }
  if (overLimit) {
    lines.add(
      'Credit limit ${formatMoney(limit)} hai; is udhaar ke baad total '
      '${formatMoney(newTotal)} ho jayega.',
    );
  }

  // "Current due Rs 8,400 · 74 din purana"
  final DateTime? oldest = customer.oldestUnpaidAt;
  if (customer.owesMoney) {
    final String age = oldest == null
        ? ''
        : ' · ${daysBetween(oldest, now)} din purana';
    lines.add('Current due ${formatMoney(customer.balancePaisa)}$age.');
  }
  return lines.join(' ');
}
