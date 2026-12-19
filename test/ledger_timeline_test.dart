import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/ledger_timeline.dart';

/// Tests for the customer timeline: running balance and day groups.
/// Amounts are in paisa.
void main() {
  LedgerEntry entry(
    int id,
    EntryType type,
    int paisa,
    DateTime when, {
    bool deleted = false,
  }) {
    return LedgerEntry(
      id: id,
      customerId: 1,
      type: type,
      amountPaisa: paisa,
      createdAt: when,
      isDeleted: deleted,
    );
  }

  test('empty khata: empty timeline', () {
    expect(buildTimeline([]), isEmpty);
  });

  test('running balance, days newest first', () {
    // Given in random order on purpose.
    final List<TimelineDay> days = buildTimeline([
      entry(3, EntryType.paymentReceived, 30000, DateTime(2026, 12, 5, 18)),
      entry(1, EntryType.creditGiven, 50000, DateTime(2026, 12, 2, 10)),
      entry(2, EntryType.creditGiven, 20000, DateTime(2026, 12, 5, 9)),
    ]);

    expect(
      [for (final d in days) d.day],
      [DateTime(2026, 12, 5), DateTime(2026, 12, 2)],
    );
    // 5 Dec: the payment (newest) first, balance after each.
    expect([for (final r in days[0].rows) r.entry.id], [3, 2]);
    expect([for (final r in days[0].rows) r.balanceAfterPaisa], [40000, 70000]);
    expect(days[1].rows.single.balanceAfterPaisa, 50000);
  });

  test('deleted entries are left out of the balance', () {
    final List<TimelineDay> days = buildTimeline([
      entry(1, EntryType.creditGiven, 50000, DateTime(2026, 12, 2)),
      entry(
        2,
        EntryType.creditGiven,
        99900,
        DateTime(2026, 12, 3),
        deleted: true,
      ),
      entry(3, EntryType.paymentReceived, 10000, DateTime(2026, 12, 4)),
    ]);
    expect(days, hasLength(2));
    expect(days.first.rows.single.balanceAfterPaisa, 40000);
  });

  test('an overpayment shows as a negative balance (advance)', () {
    final List<TimelineDay> days = buildTimeline([
      entry(1, EntryType.creditGiven, 10000, DateTime(2026, 12, 2)),
      entry(2, EntryType.paymentReceived, 15000, DateTime(2026, 12, 3)),
    ]);
    expect(days.first.rows.single.balanceAfterPaisa, -5000);
  });

  test('same time: the lower id came first', () {
    final DateTime noon = DateTime(2026, 12, 2, 12);
    final List<TimelineDay> days = buildTimeline([
      entry(2, EntryType.paymentReceived, 1000, noon),
      entry(1, EntryType.creditGiven, 5000, noon),
    ]);
    expect(
      [for (final r in days.single.rows) r.balanceAfterPaisa],
      [4000, 5000],
    );
  });

  test('day headings', () {
    final DateTime now = DateTime(2026, 12, 19, 15);
    expect(timelineDayLabel(DateTime(2026, 12, 19), now), 'Today');
    expect(timelineDayLabel(DateTime(2026, 12, 18), now), 'Yesterday');
    expect(timelineDayLabel(DateTime(2026, 12, 1), now), '1 Dec 2026');
  });
}
