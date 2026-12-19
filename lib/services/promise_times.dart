import '../core/utils/date_format.dart';

// The quick chips for "Customer kab dega?" and the times of the
// reminders before a promise. Pure functions, easy to test.

/// Day-based promises are due at this time (10:00 AM).
const int promiseHour = 10;

/// "Morning of the day" reminders come at this time (9:00 AM).
const int morningReminderHour = 9;

/// The quick choices, in Roman Urdu like people say them at the counter.
enum PromiseChoice {
  thisEvening,
  tomorrow,
  threeDays,
  oneWeek,
  monthEnd;

  String get label {
    switch (this) {
      case PromiseChoice.thisEvening:
        return 'Aaj shaam';
      case PromiseChoice.tomorrow:
        return 'Kal';
      case PromiseChoice.threeDays:
        return '3 din';
      case PromiseChoice.oneWeek:
        return '1 hafta';
      case PromiseChoice.monthEnd:
        return 'Mahine ke aakhir';
    }
  }
}

/// The date and time for a quick choice, or null when it makes no sense
/// any more ("Aaj shaam" after 6 PM).
DateTime? promiseTimeFor(PromiseChoice choice, DateTime now) {
  final DateTime day = dateOnly(now);
  DateTime at(DateTime d, int hour) => DateTime(d.year, d.month, d.day, hour);

  switch (choice) {
    case PromiseChoice.thisEvening:
      return now.hour >= 18 ? null : at(day, 19);
    case PromiseChoice.tomorrow:
      return at(day.add(const Duration(days: 1)), promiseHour);
    case PromiseChoice.threeDays:
      return at(day.add(const Duration(days: 3)), promiseHour);
    case PromiseChoice.oneWeek:
      return at(day.add(const Duration(days: 7)), promiseHour);
    case PromiseChoice.monthEnd:
      // Day 0 of next month = the last day of this month.
      DateTime last = DateTime(now.year, now.month + 1, 0);
      if (!last.isAfter(day)) last = DateTime(now.year, now.month + 2, 0);
      return at(last, promiseHour);
  }
}

/// "1 day before" is saved as this offset.
const Duration dayBeforeOffset = Duration(days: 1);

/// Turns the two checkboxes into the offsets saved with the promise
/// (how long BEFORE the promised time each extra reminder comes).
List<Duration> preReminderOffsetsFor(
  DateTime promisedAt, {
  required bool dayBefore,
  required bool morningOf,
}) {
  final DateTime morning = DateTime(
    promisedAt.year,
    promisedAt.month,
    promisedAt.day,
    morningReminderHour,
  );
  return [
    if (dayBefore) dayBeforeOffset,
    // Only if the promise is later than 9 AM that day.
    if (morningOf && promisedAt.isAfter(morning))
      promisedAt.difference(morning),
  ];
}

/// Reads the checkboxes back from saved offsets (used when moving a
/// promise to a new date, so its reminders move with it).
({bool dayBefore, bool morningOf}) preReminderChoicesOf(
  List<Duration> offsets,
) {
  return (
    dayBefore: offsets.contains(dayBeforeOffset),
    morningOf: offsets.any((d) => d != dayBeforeOffset),
  );
}

/// All reminder times for a promise still in the future, earliest first:
/// the extra ones before it, then the promised time itself.
List<DateTime> promiseReminderTimes(
  DateTime promisedAt,
  List<Duration> offsets,
  DateTime now,
) {
  final List<DateTime> times = {
    for (final Duration offset in offsets) promisedAt.subtract(offset),
    promisedAt,
  }.where((t) => t.isAfter(now)).toList()..sort();
  return times;
}
