import 'package:flutter/services.dart';

/// The filter for every "amount in rupees" box.
///
/// The app counts whole rupees. What can go in the box:
///   "1,25,000"  -> "125000"   (commas and spaces are dropped)
///   "-500"      -> "500"      (no minus)
///   "12.50"     -> "12.50"    (the dot STAYS, so the number is never
///                              quietly turned into 1250; the box then
///                              says "Rupees only" — see [rupeeProblem])
/// At most [maxDigits] digits before the dot and 2 after it.
class RupeeInputFormatter extends TextInputFormatter {
  final int maxDigits;

  const RupeeInputFormatter({this.maxDigits = 9});

  /// Just the filtering, for tests and pasted text.
  static String clean(String text, {int maxDigits = 9}) {
    final String kept = text.replaceAll(RegExp(r'[^0-9.]'), '');
    final int dot = kept.indexOf('.');
    String whole = dot < 0 ? kept : kept.substring(0, dot);
    if (whole.length > maxDigits) whole = whole.substring(0, maxDigits);
    if (dot < 0) return whole;
    // Only the first dot counts; at most 2 digits after it.
    String paisa = kept.substring(dot + 1).replaceAll('.', '');
    if (paisa.length > 2) paisa = paisa.substring(0, 2);
    return '$whole.$paisa';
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

/// The message for an amount box that has paisa in it ("12.50"), or null
/// when it is fine. Every amount check asks this first.
String? rupeeProblem(String? text) =>
    (text ?? '').contains('.') ? 'Rupees only, no paisa (e.g. 12)' : null;

/// The whole rupees in an amount box: "1250" -> 1250, "12.50" -> 12,
/// "" -> null. For boxes without a check message (a filter, a quick
/// dialog): paisa are simply left out, never turned into more rupees.
int? wholeRupees(String text) => int.tryParse(text.trim().split('.').first);
