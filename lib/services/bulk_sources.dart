import '../core/utils/date_format.dart';
import '../models/customer.dart';
import 'customer_directory.dart';
import 'customer_status.dart';

// Which customers a bulk reminder starts with.
// Pure functions, easy to test.

/// The lists you can pick for "Bulk reminders".
enum BulkSource {
  allWithDues,
  overdue,
  aging0to30,
  aging31to60,
  aging61to90,
  aging90plus,
  amountAbove,
  brokenPromise,
  highRisk;

  String get label {
    switch (this) {
      case BulkSource.allWithDues:
        return 'All with dues';
      case BulkSource.overdue:
        return 'Overdue only';
      case BulkSource.aging0to30:
        return 'Udhaar 0–30 days old';
      case BulkSource.aging31to60:
        return 'Udhaar 31–60 days old';
      case BulkSource.aging61to90:
        return 'Udhaar 61–90 days old';
      case BulkSource.aging90plus:
        return 'Udhaar over 90 days old';
      case BulkSource.amountAbove:
        return 'Owes more than an amount';
      case BulkSource.brokenPromise:
        return 'Broken promise';
      case BulkSource.highRisk:
        return 'High risk';
    }
  }
}

/// Age in days of a customer's oldest unpaid udhaar, or null.
int? oldestUnpaidDays(Customer customer, DateTime now) {
  final DateTime? oldest = customer.oldestUnpaidAt;
  return oldest == null ? null : daysBetween(oldest, now);
}

/// True if the customer is in the chosen list. Only customers who owe
/// money are ever in a list.
bool inBulkSource(
  Customer customer,
  BulkSource source,
  DirectoryContext context, {
  int minAmountPaisa = 0,
}) {
  if (!customer.owesMoney || customer.isArchived) return false;
  bool ageBetween(int from, int? to) {
    final int? age = oldestUnpaidDays(customer, context.now);
    if (age == null) return false;
    return age >= from && (to == null || age <= to);
  }

  switch (source) {
    case BulkSource.allWithDues:
      return true;
    case BulkSource.overdue:
      return overduePaisaOf(
            customer,
            context.now,
            graceDays: context.graceDays,
          ) >
          0;
    case BulkSource.aging0to30:
      return ageBetween(0, 30);
    case BulkSource.aging31to60:
      return ageBetween(31, 60);
    case BulkSource.aging61to90:
      return ageBetween(61, 90);
    case BulkSource.aging90plus:
      return ageBetween(91, null);
    case BulkSource.amountAbove:
      return customer.balancePaisa > minAmountPaisa;
    case BulkSource.brokenPromise:
      return context.brokenPromiseIds.contains(customer.id);
    case BulkSource.highRisk:
      return isHighRisk(customer, context);
  }
}

/// The customers in the list, highest balance first.
List<Customer> bulkCandidates(
  List<Customer> customers,
  BulkSource source,
  DirectoryContext context, {
  int minAmountPaisa = 0,
}) {
  return customers
      .where(
        (c) => inBulkSource(c, source, context, minAmountPaisa: minAmountPaisa),
      )
      .toList()
    ..sort((a, b) => b.balancePaisa.compareTo(a.balancePaisa));
}

/// "23 selected · Rs 112,000": how many are ticked and what they owe.
({int count, int totalPaisa}) selectionTotals(
  List<Customer> customers,
  Set<int> selectedIds,
) {
  int count = 0, total = 0;
  for (final Customer c in customers) {
    if (!selectedIds.contains(c.id)) continue;
    count++;
    total += c.balancePaisa;
  }
  return (count: count, totalPaisa: total);
}
