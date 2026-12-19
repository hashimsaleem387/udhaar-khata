// The amount typed on Quick add's number pad, as whole rupees in text.
// Pure functions: easy to test.

/// The most rupee digits allowed (up to Rs 9,999,999).
const int maxAmountDigits = 7;

/// The keys on the pad besides 0–9.
const String backspaceKey = 'back';
const String doubleZeroKey = '00';

/// The text after pressing `key`. No leading zeros, at most 7 digits.
///   ''    + '5'    → '5'
///   '5'   + '00'   → '500'
///   '0'   + '7'    → '7'
///   '500' + back   → '50'
String pressAmountKey(String current, String key) {
  if (key == backspaceKey) {
    return current.isEmpty ? '' : current.substring(0, current.length - 1);
  }
  if (!RegExp(r'^[0-9]+$').hasMatch(key)) return current;
  final String next = '$current$key'.replaceFirst(RegExp(r'^0+'), '');
  return next.length > maxAmountDigits ? current : next;
}

/// The amount in rupees, or 0 when empty.
int amountRupees(String text) => int.tryParse(text) ?? 0;

/// Customers for Quick add: the most recently active first (they are the
/// ones at the counter most often), then everyone else A to Z.
List<T> recentFirst<T>(
  List<T> items, {
  required DateTime? Function(T) lastActivity,
  required String Function(T) name,
}) {
  return items.toList()..sort((a, b) {
    final DateTime? x = lastActivity(a);
    final DateTime? y = lastActivity(b);
    if (x != null && y != null && x != y) return y.compareTo(x);
    if (x == null && y != null) return 1;
    if (x != null && y == null) return -1;
    return name(a).toLowerCase().compareTo(name(b).toLowerCase());
  });
}
