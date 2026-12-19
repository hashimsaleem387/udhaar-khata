import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/open_credit.dart';
import 'package:udhaar_khata/services/customer_status.dart';

/// Tests for the status dots and the home screen card numbers.
/// Amounts are in paisa.
void main() {
  // "Now" is 19 Dec 2026, 3 PM. Grace is 1 day.
  final DateTime now = DateTime(2026, 12, 19, 15);
  const int grace = 1;

  /// A customer who owes the given open udhaar (due day of December).
  Customer owing(List<(int dueDay, int paisa)> credits) {
    final List<OpenCredit> open = [
      for (final (dueDay, paisa) in credits)
        OpenCredit(dueDate: DateTime(2026, 12, dueDay), remainingPaisa: paisa),
    ];
    return Customer(
      id: 1,
      name: 'A',
      createdAt: DateTime(2026, 1, 1),
      balancePaisa: open.fold(0, (sum, c) => sum + c.remainingPaisa),
      openCredits: open,
    );
  }

  CustomerStatus status(Customer c, {bool broken = false}) =>
      statusOf(c, now: now, graceDays: grace, hasBrokenPromise: broken);

  test('owes nothing (or an advance): cleared', () {
    expect(status(Customer(name: 'A', createdAt: now)), CustomerStatus.cleared);
    expect(
      status(Customer(name: 'A', createdAt: now, balancePaisa: -500)),
      CustomerStatus.cleared,
    );
  });

  test('due in more than 2 days: on track', () {
    expect(status(owing([(25, 50000)])), CustomerStatus.onTrack);
  });

  test('due within 2 days, today, or in the grace day: due soon', () {
    expect(status(owing([(21, 50000)])), CustomerStatus.dueSoon); // in 2 days
    expect(status(owing([(19, 50000)])), CustomerStatus.dueSoon); // today
    expect(status(owing([(18, 50000)])), CustomerStatus.dueSoon); // grace day
  });

  test('past due date + grace days: overdue', () {
    expect(status(owing([(17, 50000)])), CustomerStatus.overdue);
    // One late udhaar is enough, even if another is not due yet.
    expect(status(owing([(25, 50000), (10, 1000)])), CustomerStatus.overdue);
  });

  test('a broken promise beats everything else while they owe', () {
    expect(
      status(owing([(25, 50000)]), broken: true),
      CustomerStatus.brokenPromise,
    );
    // ...but not once they have paid everything.
    expect(
      status(Customer(name: 'A', createdAt: now), broken: true),
      CustomerStatus.cleared,
    );
  });

  test('overdue amount counts only the late udhaar', () {
    final Customer c = owing([(10, 30000), (18, 20000), (25, 50000)]);
    expect(overduePaisaOf(c, now, graceDays: grace), 30000);
    expect(overduePaisaOf(c, now, graceDays: 0), 50000);
    expect(c.earliestDueDate, DateTime(2026, 12, 10));
  });

  test('home cards add up all customers', () {
    final PortfolioSummary s = PortfolioSummary.from(
      [
        owing([(10, 30000), (25, 50000)]), // owes 800, 300 overdue
        owing([(25, 20000)]), // owes 200, not late
        Customer(name: 'Advance', createdAt: now, balancePaisa: -10000),
        Customer(name: 'Settled', createdAt: now),
      ],
      now: now,
      graceDays: grace,
    );
    expect(s.totalOutstandingPaisa, 100000); // the advance is not subtracted
    expect(s.overduePaisa, 30000);
    expect(s.customersOwing, 2);
    expect(s.overdueCustomers, 1);
  });
}
