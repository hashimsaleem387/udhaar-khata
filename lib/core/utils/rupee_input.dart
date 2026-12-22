import 'package:flutter/services.dart';

/// The filter for every "amount in rupees" box.
///
/// The app counts whole rupees, so:
///   "1,25,000"  -> "125000"   (commas and spaces are ignored)
///   "12.50"     -> "12"       (NOT "1250": anything after a dot is
///                              dropped, so a typed or pasted decimal
///                              can never make an amount 100x bigger)
///   "-500"      -> "500"
/// and at most [maxDigits] digits are kept, so the number always fits.
class RupeeInputFormatter extends TextInputFormatter {
  final int maxDigits;

  const RupeeInputFormatter({this.maxDigits = 9});

  /// Just the filtering, for tests and pasted text.
  static String clean(String text, {int maxDigits = 9}) {
    final int dot = text.indexOf('.');
    final String whole = dot < 0 ? text : text.substring(0, dot);
    final String digits = whole.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length > maxDigits ? digits.substring(0, maxDigits) : digits;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String cleaned = clean(newValue.text, maxDigits: maxDigits);
    if (cleaned == newValue.text) return newValue;
    // Something was removed: keep the cursor at the end.
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: cleaned.length),
    );
  }
}
