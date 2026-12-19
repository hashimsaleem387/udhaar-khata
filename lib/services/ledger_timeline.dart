import '../core/utils/date_format.dart';
import '../models/ledger_entry.dart';

// Turns a customer's entries into the timeline on their screen:
// grouped by day, newest first, with the balance after each entry.

/// One entry and what the customer owed right after it, in paisa.
class TimelineRow {
  final LedgerEntry entry;
  final int balanceAfterPaisa;

  const TimelineRow({required this.entry, required this.balanceAfterPaisa});
}

/// All the entries of one day.
class TimelineDay {
  final DateTime day;
  final List<TimelineRow> rows;

  const TimelineDay({required this.day, required this.rows});
}

/// Builds the timeline. Deleted entries are left out.
///
/// The running balance is added up from the OLDEST entry forward, then
/// the days (and the entries in each day) are shown newest first.
List<TimelineDay> buildTimeline(List<LedgerEntry> entries) {
  final List<LedgerEntry> oldestFirst =
      entries.where((e) => !e.isDeleted).toList()..sort((a, b) {
        final int byTime = a.createdAt.compareTo(b.createdAt);
        return byTime != 0 ? byTime : (a.id ?? 0).compareTo(b.id ?? 0);
      });

  // 1. Walk forward, keeping the running balance.
  final List<TimelineRow> rows = [];
  int balance = 0;
  for (final LedgerEntry entry in oldestFirst) {
    balance += entry.signedAmountPaisa;
    rows.add(TimelineRow(entry: entry, balanceAfterPaisa: balance));
  }

  // 2. Group by day, walking backwards so the newest comes first.
  final List<TimelineDay> days = [];
  for (final TimelineRow row in rows.reversed) {
    final DateTime day = dateOnly(row.entry.createdAt);
    if (days.isEmpty || days.last.day != day) {
      days.add(TimelineDay(day: day, rows: []));
    }
    days.last.rows.add(row);
  }
  return days;
}

/// The heading above a day: "Today", "Yesterday" or "17 Dec 2026".
String timelineDayLabel(DateTime day, DateTime now) {
  final int ago = daysBetween(day, now);
  if (ago == 0) return 'Today';
  if (ago == 1) return 'Yesterday';
  return formatDate(day);
}
