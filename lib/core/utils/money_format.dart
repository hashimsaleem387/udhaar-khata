// Shows rupee amounts the way people read them in the shop.
// Written by hand so we don't need an extra package for one function.

/// Turns a number of rupees into text with commas: 12400 -> "Rs 12,400".
///
/// Commas go every 3 digits from the right (12,400 · 1,250,000).
/// Negative numbers keep their minus sign: -500 -> "Rs -500".
String formatRupees(int amount) {
  // Work with the digits only; add the minus sign back at the end.
  final String digits = amount.abs().toString();

  // Walk through the digits from left to right. Put a comma before a
  // digit when the number of digits still to come is a multiple of 3.
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    final int remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) out.write(',');
    out.write(digits[i]);
  }

  final String sign = amount < 0 ? '-' : '';
  return 'Rs $sign$out';
}
