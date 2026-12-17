// Small helpers for showing and saving dates.
// Written by hand so we don't need an extra package for a few functions.

/// Short month names. Index 0 is January.
const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Shows a date the way people read it: "17 Dec 2026".
String formatDate(DateTime date) {
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

/// Turns a date into "2026-12-17" for saving in the database.
/// `padLeft(2, '0')` turns 5 into "05", so every date has the same length.
String toDateOnlyString(DateTime date) {
  final String month = date.month.toString().padLeft(2, '0');
  final String day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// Today's date with the time removed (midnight).
DateTime today() {
  final DateTime now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}
