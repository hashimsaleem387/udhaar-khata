import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/open_credit.dart';
import 'package:udhaar_khata/services/bulk_sources.dart';
import 'package:udhaar_khata/services/customer_directory.dart';

/// Which customers each bulk reminder list starts with.
void main() {
  final DateTime now = DateTime(2026, 12, 20);

  Customer customer(
    int id,
    int balance, {
    int ageDays = 0,
    int dueInDays = 5,
    bool archived = false,
  }) {
    return Customer(
      id: id,
      name: 'C$id',
      phone: '+92300000000$id',
      createdAt: DateTime(2026, 1, 1),
      isArchived: archived,
      balancePaisa: balance,
      oldestUnpaidAt: balance > 0
          ? now.subtract(Duration(days: ageDays))
          : null,
      openCredits: balance > 0
          ? [
              OpenCredit(
                dueDate: now.add(Duration(days: dueInDays)),
                remainingPaisa: balance,
              ),
            ]
          : const [],
    );
  }

  final List<Customer> all = [
    customer(1, 50000, ageDays: 10), // Rs 500, fresh
    customer(2, 900000, ageDays: 45, dueInDays: -20), // overdue, 45 days
    customer(3, 200000, ageDays: 75, dueInDays: -60),
    customer(4, 300000, ageDays: 120, dueInDays: -100),
    customer(5, 0), // settled
    customer(6, 70000, archived: true),
  ];
  final DirectoryContext context = DirectoryContext(
    now: now,
    graceDays: 1,
    brokenPromiseIds: {3},
  );

  List<int?> ids(BulkSource source, {int min = 0}) => [
    for (final Customer c in bulkCandidates(
      all,
      source,
      context,
      minAmountPaisa: min,
    ))
      c.id,
  ];

  test('all with dues: highest balance first, no settled or archived', () {
    expect(ids(BulkSource.allWithDues), [2, 4, 3, 1]);
  });

  test('overdue only', () {
    expect(ids(BulkSource.overdue), [2, 4, 3]);
  });

  test('aging buckets by the oldest unpaid udhaar', () {
    expect(ids(BulkSource.aging0to30), [1]);
    expect(ids(BulkSource.aging31to60), [2]);
    expect(ids(BulkSource.aging61to90), [3]);
    expect(ids(BulkSource.aging90plus), [4]);
  });

  test('owes more than an amount', () {
    expect(ids(BulkSource.amountAbove, min: 250000), [2, 4]);
  });

  test('broken promise and high risk', () {
    expect(ids(BulkSource.brokenPromise), [3]);
    // 3 broke a promise; 3 and 4 are more than 30 days overdue.
    expect(ids(BulkSource.highRisk), [4, 3]);
  });

  test('selection totals count only the ticked customers', () {
    final ({int count, int totalPaisa}) totals = selectionTotals(all, {1, 2});
    expect(totals.count, 2);
    expect(totals.totalPaisa, 950000);
  });
}
