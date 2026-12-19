// Small helpers for showing and saving dates.

/// Short month names. Index 0 is January.
const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Shows a date the way people read it: "17 Dec 2026".
String formatDate(DateTime date) {
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

/// Shows only the time: "3:05 PM".
String formatTime(DateTime date) {
  final int hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final String minute = date.minute.toString().padLeft(2, '0');
  final String amPm = date.hour < 12 ? 'AM' : 'PM';
  return '$hour12:$minute $amPm';
}

/// Shows a date and time: "17 Dec 2026, 3:05 PM".
String formatDateTime(DateTime date) =>
    '${formatDate(date)}, ${formatTime(date)}';

/// True when the real time of an entry is unknown. Entries added for an
/// earlier day (and the ones copied from the old database) are saved at
/// exactly 12:00:00 midday, because nobody typed a time for them.
bool isUnknownTime(DateTime date) =>
    date.hour == 12 &&
    date.minute == 0 &&
    date.second == 0 &&
    date.millisecond == 0;

/// Turns a date into "2026-12-17" for saving in the database.
/// `padLeft(2, '0')` turns 5 into "05", so every date has the same length
/// and sorting the text also sorts the dates.
String toDateOnlyString(DateTime date) {
  final String month = date.month.toString().padLeft(2, '0');
  final String day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// The same day with the time removed (midnight).
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// Today's date with the time removed (midnight).
DateTime today() => dateOnly(DateTime.now());

/// Whole calendar days from `from` to `to` (the times are ignored):
/// 17 Dec 11 PM -> 18 Dec 1 AM counts as 1 day.
int daysBetween(DateTime from, DateTime to) {
  // UTC dates avoid a wrong answer on days when the clocks change.
  final DateTime a = DateTime.utc(from.year, from.month, from.day);
  final DateTime b = DateTime.utc(to.year, to.month, to.day);
  return b.difference(a).inDays;
}

/// A short "how long ago": "today", "yesterday", "5 days ago", or the
/// date itself when it is a week or more ago.
String formatRelativeDay(DateTime date, DateTime now) {
  final int days = daysBetween(date, now);
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return '$days days ago';
  return formatDate(date);
}

/// Reads a date saved as text, or null if there is none.
DateTime? parseDateOrNull(Object? value) =>
    value == null ? null : DateTime.parse(value as String);
