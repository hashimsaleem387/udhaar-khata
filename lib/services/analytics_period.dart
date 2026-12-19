import '../core/utils/date_format.dart';

/// The date-range choices at the top of Analytics.
enum AnalyticsPeriod {
  thisMonth,
  lastMonth,
  threeMonths,
  sixMonths,
  custom;

  String get label {
    switch (this) {
      case AnalyticsPeriod.thisMonth:
        return 'This month';
      case AnalyticsPeriod.lastMonth:
        return 'Last month';
      case AnalyticsPeriod.threeMonths:
        return '3 months';
      case AnalyticsPeriod.sixMonths:
        return '6 months';
      case AnalyticsPeriod.custom:
        return 'Custom';
    }
  }
}

/// A range of days: from `start` (midnight) up to, but not including,
/// `end` (midnight). So 1 Dec to 1 Jan is the whole of December.
class Period {
  final DateTime start;
  final DateTime end;

  const Period(this.start, this.end);

  bool contains(DateTime moment) =>
      !moment.isBefore(start) && moment.isBefore(end);

  int get days => daysBetween(start, end);

  /// The same number of days just before this one (for "vs before").
  Period previous() =>
      Period(DateTime(start.year, start.month, start.day - days), start);

  /// "1 Dec 2026 – 31 Dec 2026".
  String get label =>
      '${formatDate(start)} – ${formatDate(end.subtract(const Duration(days: 1)))}';

  @override
  bool operator ==(Object other) =>
      other is Period && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// The range for a choice. "This month" and the "N months" choices end
/// today (tomorrow at midnight); "Last month" is the whole month before.
/// `custom` uses the days you picked (both included).
Period periodFor(
  AnalyticsPeriod choice,
  DateTime now, {
  DateTime? customStart,
  DateTime? customEnd,
}) {
  final DateTime tomorrow = dateOnly(now).add(const Duration(days: 1));
  switch (choice) {
    case AnalyticsPeriod.thisMonth:
      return Period(DateTime(now.year, now.month), tomorrow);
    case AnalyticsPeriod.lastMonth:
      return Period(
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month),
      );
    case AnalyticsPeriod.threeMonths:
      return Period(DateTime(now.year, now.month - 2), tomorrow);
    case AnalyticsPeriod.sixMonths:
      return Period(DateTime(now.year, now.month - 5), tomorrow);
    case AnalyticsPeriod.custom:
      final DateTime start = dateOnly(customStart ?? now);
      final DateTime last = dateOnly(customEnd ?? now);
      return Period(start, last.add(const Duration(days: 1)));
  }
}
