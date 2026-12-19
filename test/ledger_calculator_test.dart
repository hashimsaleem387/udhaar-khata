import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/ledger_calculator.dart';

/// Tests for the balance and FIFO ("oldest udhaar is paid first") logic.
/// Amounts are in paisa: 100000 = Rs 1,000.
void main() {
  int nextId = 1;

  /// A short way to make an entry on a given day of December 2026.
  LedgerEntry e(
    EntryType type,
    int paisa,
    int day, {
    int? dueDay,
    bool deleted = false,
  }) => LedgerEntry(
    id: nextId++,
    customerId: 1,
    type: type,
    amountPaisa: paisa,
    createdAt: DateTime(2026, 12, day, 10),
    dueDate: dueDay == null ? null : DateTime(2026, 12, dueDay),
    isDeleted: deleted,
  );

  const credit = EntryType.creditGiven;
  const payment = EntryType.paymentReceived;

  test('no entries: everything is zero', () {
    final s = summarizeLedger([]);
    expect(s.balancePaisa, 0);
    expect(s.oldestUnpaidAt, isNull);
    expect(s.lastActivityAt, isNull);
  });

  test('balance = credit - payments - write-offs, plus adjustments', () {
    final s = summarizeLedger([
      e(credit, 100000, 1),
      e(credit, 50000, 2),
      e(payment, 30000, 3),
      e(EntryType.writeOff, 20000, 4),
      e(EntryType.adjustment, 5000, 5),
    ]);
    expect(s.balancePaisa, 100000 + 50000 - 30000 - 20000 + 5000);
    expect(s.totalCreditPaisa, 150000);
    expect(s.totalPaidPaisa, 30000);
    expect(s.totalWrittenOffPaisa, 20000);
  });

  test('deleted entries are ignored', () {
    final s = summarizeLedger([
      e(credit, 100000, 1),
      e(credit, 70000, 2, deleted: true),
    ]);
    expect(s.balancePaisa, 100000);
    expect(s.credits.length, 1);
  });

  test('FIFO: a payment clears the OLDEST udhaar first', () {
    final s = summarizeLedger([
      e(credit, 100000, 1), // Rs 1,000 on 1 Dec
      e(credit, 50000, 5), // Rs 500 on 5 Dec
      e(payment, 120000, 8), // Rs 1,200: clears 1 Dec, Rs 200 of 5 Dec
    ]);
    expect(s.balancePaisa, 30000);
    expect(s.credits[0].remainingPaisa, 0);
    expect(s.credits[0].clearedAt, DateTime(2026, 12, 8, 10));
    expect(s.credits[1].remainingPaisa, 30000);
    // The oldest UNPAID udhaar is now the one from 5 Dec.
    expect(s.oldestUnpaidAt, DateTime(2026, 12, 5, 10));
    expect(s.openCredits.length, 1);
  });

  test('entries can arrive in any order', () {
    final s = summarizeLedger([
      e(payment, 120000, 8),
      e(credit, 50000, 5),
      e(credit, 100000, 1),
    ]);
    expect(s.oldestUnpaidAt, DateTime(2026, 12, 5, 10));
    expect(s.lastActivityAt, DateTime(2026, 12, 8, 10));
    expect(s.lastPaymentAt, DateTime(2026, 12, 8, 10));
  });

  test('paying too much gives an advance, used by the next udhaar', () {
    final s1 = summarizeLedger([e(credit, 50000, 1), e(payment, 80000, 2)]);
    expect(s1.balancePaisa, -30000);
    expect(s1.advancePaisa, 30000);
    expect(s1.oldestUnpaidAt, isNull);

    final s2 = summarizeLedger([
      e(credit, 50000, 1),
      e(payment, 80000, 2),
      e(credit, 100000, 3), // Rs 300 of this is already paid by the advance
    ]);
    expect(s2.balancePaisa, 70000);
    expect(s2.advancePaisa, 0);
    expect(s2.credits.last.remainingPaisa, 70000);
  });

  test('a negative adjustment works like a payment', () {
    final s = summarizeLedger([
      e(credit, 100000, 1),
      e(EntryType.adjustment, -40000, 2),
    ]);
    expect(s.balancePaisa, 60000);
    expect(s.credits.single.remainingPaisa, 60000);
  });

  test('overdue counts only unpaid money past due date + grace days', () {
    final s = summarizeLedger([
      e(credit, 100000, 1, dueDay: 8), // due 8 Dec
      e(credit, 50000, 10, dueDay: 17), // due 17 Dec
      e(payment, 40000, 11),
    ]);
    // On 9 Dec with 1 grace day, 8 Dec is not late yet.
    expect(s.overduePaisa(DateTime(2026, 12, 9), graceDays: 1), 0);
    // On 10 Dec it is: Rs 1,000 - Rs 400 paid = Rs 600 overdue.
    expect(s.overduePaisa(DateTime(2026, 12, 10), graceDays: 1), 60000);
    // On 20 Dec both are late.
    expect(s.overduePaisa(DateTime(2026, 12, 20), graceDays: 1), 110000);
  });

  test('isPastDue respects grace days', () {
    final due = DateTime(2026, 12, 10);
    expect(isPastDue(due, DateTime(2026, 12, 10, 23)), isFalse);
    expect(isPastDue(due, DateTime(2026, 12, 11)), isTrue);
    expect(isPastDue(due, DateTime(2026, 12, 11), graceDays: 1), isFalse);
    expect(isPastDue(due, DateTime(2026, 12, 12), graceDays: 1), isTrue);
  });
}
