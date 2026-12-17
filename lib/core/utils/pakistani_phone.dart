/// Checks and tidies Pakistani mobile numbers.
///
/// Every number is saved in ONE format: "0300-1234567".
/// That way the same number never appears in two different styles,
/// and Milestone 6 can turn it into a WhatsApp link easily.
class PakistaniPhone {
  PakistaniPhone._();

  /// Turns what the user typed into "03XX-XXXXXXX".
  /// Returns null if it is not a valid Pakistani mobile number.
  ///
  /// Accepted examples (all become "0300-1234567"):
  ///   03001234567,  0300-1234567,  0300 1234567,
  ///   +923001234567,  923001234567
  static String? normalize(String input) {
    // Keep only the digits: removes spaces, dashes and the "+".
    String digits = input.replaceAll(RegExp(r'[^0-9]'), '');

    // Country code 92 at the start -> replace it with 0.
    // (A Pakistani mobile with 92 has 12 digits: 92 3XX XXXXXXX.)
    if (digits.startsWith('92') && digits.length == 12) {
      digits = '0${digits.substring(2)}';
    }

    // A mobile number is 11 digits and starts with 03.
    final bool valid = RegExp(r'^03\d{9}$').hasMatch(digits);
    if (!valid) return null;

    // "03001234567" -> "0300" + "-" + "1234567"
    return '${digits.substring(0, 4)}-${digits.substring(4)}';
  }

  /// Turns a number into the international format WhatsApp needs:
  /// "0300-1234567" -> "923001234567" (92 = Pakistan, no leading 0,
  /// no "+", no dash). Returns null if the number is not valid.
  static String? toInternational(String input) {
    final String? local = normalize(input);
    if (local == null) return null;
    // Remove the dash, then swap the leading 0 for 92.
    final String digits = local.replaceAll('-', '');
    return '92${digits.substring(1)}';
  }
}
