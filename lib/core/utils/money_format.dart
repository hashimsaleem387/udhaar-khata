import 'package:intl/intl.dart';

// All money in the app is saved as whole PAISA (Rs 1 = 100 paisa), in an
// `int`. We never use `double` for money: doubles can't store some
// numbers exactly (0.1 + 0.2 = 0.30000000000000004), and a khata must
// always add up to the exact paisa.

/// How many paisa are in one rupee.
const int paisaPerRupee = 100;

/// Turns whole rupees into paisa: 500 -> 50000.
int rupeesToPaisa(int rupees) => rupees * paisaPerRupee;

/// Comma style for amounts.
///
/// '#,##0'    -> Rs 112,000   (international style, used now)
/// '#,##,##0' -> Rs 1,12,000  (lakh style: change this one line to switch)
const String _groupingPattern = '#,##0';

/// Formats whole rupees with commas. Made once and reused (it's faster).
final NumberFormat _wholeRupees = NumberFormat(_groupingPattern, 'en_US');

/// Formats rupees with 2 paisa digits, for amounts like Rs 12.50.
final NumberFormat _rupeesWithPaisa = NumberFormat(
  '$_groupingPattern.00',
  'en_US',
);

/// Shows an amount saved in paisa the way people read it in the shop:
///   1240000 -> "Rs 12,400"
///   1250    -> "Rs 12.50"   (paisa digits only appear when needed)
///   -50000  -> "Rs -500"
String formatMoney(int paisa) {
  final String sign = paisa < 0 ? '-' : '';
  final int abs = paisa.abs();

  // `%` gives the remainder: 1250 % 100 = 50 paisa left over.
  final String digits = abs % paisaPerRupee == 0
      ? _wholeRupees.format(abs ~/ paisaPerRupee)
      : _rupeesWithPaisa.format(abs / paisaPerRupee);

  return 'Rs $sign$digits';
}

/// The amount without "Rs ": 1240000 -> "12,400". Used in reminder
/// messages, where the template writes "Rs {amount}" itself.
String formatAmountNumber(int paisa) => formatMoney(paisa).substring(3);
