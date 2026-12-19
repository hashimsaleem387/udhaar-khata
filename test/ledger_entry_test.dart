import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/date_format.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';

/// Tests for the ledger entry model and the date helpers.
void main() {
  final DateTime when = DateTime(2026, 3, 5, 14, 30);

  LedgerEntry entry(EntryType type, int paisa) => LedgerEntry(
    customerId: 1,
    type: type,
    amountPaisa: paisa,
    createdAt: when,
  );

  test(
    'udhaar adds; payment and write-off take away; adjustment keeps its sign',
    () {
      expect(entry(EntryType.creditGiven, 50000).signedAmountPaisa, 50000);
      expect(entry(EntryType.paymentReceived, 20000).signedAmountPaisa, -20000);
      expect(entry(EntryType.writeOff, 10000).signedAmountPaisa, -10000);
      expect(entry(EntryType.adjustment, 3000).signedAmountPaisa, 3000);
      expect(entry(EntryType.adjustment, -3000).signedAmountPaisa, -3000);

      expect(entry(EntryType.creditGiven, 1).increasesDue, isTrue);
      expect(entry(EntryType.paymentReceived, 1).increasesDue, isFalse);
    },
  );

  test('toMap and fromMap keep the same data', () {
    final original = LedgerEntry(
      customerId: 3,
      type: EntryType.creditGiven,
      amountPaisa: 120000,
      createdAt: when,
      dueDate: DateTime(2026, 3, 12),
      note: 'Atta 10kg',
      editedAt: DateTime(2026, 3, 6, 9),
      editReason: 'typo',
    );

    final Map<String, Object?> row = original.toMap();
    // Saved as plain text in the database.
    expect(row['type'], 'creditGiven');
    expect(row['due_date'], '2026-03-12');
    expect(row['is_deleted'], 0);

    // Pretend the database gave it id 9, then read it back.
    final loaded = LedgerEntry.fromMap({...row, 'id': 9});
    expect(loaded.id, 9);
    expect(loaded.customerId, 3);
    expect(loaded.type, EntryType.creditGiven);
    expect(loaded.amountPaisa, 120000);
    expect(loaded.createdAt, when);
    expect(loaded.dueDate, DateTime(2026, 3, 12));
    expect(loaded.note, 'Atta 10kg');
    expect(loaded.isDeleted, isFalse);
    expect(loaded.editedAt, DateTime(2026, 3, 6, 9));
    expect(loaded.editReason, 'typo');
  });

  test('dates are shown and saved correctly', () {
    expect(formatDate(when), '5 Mar 2026');
    expect(formatDateTime(when), '5 Mar 2026, 2:30 PM');
    expect(formatDateTime(DateTime(2026, 3, 5, 0, 5)), '5 Mar 2026, 12:05 AM');
    expect(toDateOnlyString(when), '2026-03-05');
  });

  test('daysBetween counts calendar days, not hours', () {
    expect(
      daysBetween(DateTime(2026, 12, 17, 23), DateTime(2026, 12, 18, 1)),
      1,
    );
    expect(daysBetween(DateTime(2026, 12, 17), DateTime(2026, 12, 17, 22)), 0);
    expect(daysBetween(DateTime(2026, 2, 27), DateTime(2026, 3, 2)), 3);
  });
}
