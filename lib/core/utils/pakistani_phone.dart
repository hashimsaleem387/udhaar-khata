/// Checks and tidies Pakistani mobile numbers.
///
/// A number can be typed many ways (03001234567, 0300-1234567,
/// +92 300 1234567...). We SAVE every number in one format, "+923001234567",
/// so the same person is never saved twice in two styles. On screen we
/// SHOW the friendlier "0300-1234567".
class PakistaniPhone {
  PakistaniPhone._();

  /// Pulls out the 10 digits after the 0, e.g. "3001234567".
  /// Returns null if it is not a valid Pakistani mobile number.
  static String? _core(String input) {
    // Keep only the digits: removes spaces, dashes and the "+".
    String digits = input.replaceAll(RegExp(r'[^0-9]'), '');

    // Country code 92 at the start -> replace it with 0.
    // (A Pakistani mobile with 92 has 12 digits: 92 3XX XXXXXXX.)
    if (digits.startsWith('92') && digits.length == 12) {
      digits = '0${digits.substring(2)}';
    }

    // A mobile number is 11 digits and starts with 03.
    if (!RegExp(r'^03\d{9}$').hasMatch(digits)) return null;
    return digits.substring(1);
  }

  /// True if `input` is a valid Pakistani mobile number.
  static bool isValid(String input) => _core(input) != null;

  /// The SAVED format: "0300-1234567" -> "+923001234567".
  /// Returns null if the number is not valid.
  static String? normalize(String input) {
    final String? core = _core(input);
    return core == null ? null : '+92$core';
  }

  /// The SHOWN format: "+923001234567" -> "0300-1234567".
  /// If the number isn't valid, it is shown exactly as it was saved.
  static String display(String input) {
    final String? core = _core(input);
    if (core == null) return input;
    return '0${core.substring(0, 3)}-${core.substring(3)}';
  }

  /// The format wa.me links need: "923001234567" (no "+", no dash).
  /// Returns null if the number is not valid.
  static String? toInternational(String input) {
    final String? core = _core(input);
    return core == null ? null : '92$core';
  }
}
