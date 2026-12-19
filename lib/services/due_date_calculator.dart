import '../core/utils/date_format.dart';

// Decides when an udhaar should be paid back.

/// The due date (a day, no time) for an udhaar given on `creditDate`.
///
/// The first rule that applies wins:
/// 1. A promise date ("Customer kab dega?"), if one was set.
/// 2. The customer's fixed monthly day (e.g. the 10th, salary day).
/// 3. The customer's own number of days to pay.
/// 4. The shop's default number of days (Settings).
DateTime dueDateFor({
  required DateTime creditDate,
  DateTime? promiseDate,
  int? fixedMonthlyDueDay,
  int? customerDueDays,
  required int globalDueDays,
}) {
  if (promiseDate != null) return dateOnly(promiseDate);
  if (fixedMonthlyDueDay != null) {
    return nextMonthlyDay(creditDate, fixedMonthlyDueDay);
  }
  final int days = customerDueDays ?? globalDueDays;
  // DateTime fixes "day 35" into the next month by itself.
  return DateTime(creditDate.year, creditDate.month, creditDate.day + days);
}

/// The next `day`-of-the-month strictly AFTER `after`'s day.
///
/// Udhaar on 5 Mar with day 10 -> 10 Mar. On 10 Mar -> 10 Apr.
/// Short months use their last day: day 31 in February -> 28 (or 29) Feb.
DateTime nextMonthlyDay(DateTime after, int day) {
  final DateTime start = dateOnly(after);
  final DateTime thisMonth = _clampedDay(start.year, start.month, day);
  if (thisMonth.isAfter(start)) return thisMonth;
  return _clampedDay(start.year, start.month + 1, day);
}

/// `day` in the given month, or the month's last day if it is shorter.
DateTime _clampedDay(int year, int month, int day) {
  // Day 0 of the NEXT month is the last day of THIS month.
  final int lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, day > lastDay ? lastDay : day);
}
