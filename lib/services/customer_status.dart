import '../core/utils/date_format.dart';
import '../models/customer.dart';
import '../models/open_credit.dart';
import 'ledger_calculator.dart';

// Decides the coloured status dot next to each customer, and adds up
// the numbers for the home screen cards. Pure functions, easy to test.

/// The status of one customer, from best to worst.
enum CustomerStatus {
  /// Owes nothing (green).
  cleared,

  /// Owes money, but nothing is due in the next few days (grey).
  onTrack,

  /// Something is due within [dueSoonDays] days, or is in its grace
  /// days (amber).
  dueSoon,

  /// Some udhaar is past its due date + grace days (red).
  overdue,

  /// Their latest promise to pay was broken (purple).
  brokenPromise;

  /// The words shown on screen (also read out by screen readers).
  String get label {
    switch (this) {
      case CustomerStatus.cleared:
        return 'Cleared';
      case CustomerStatus.onTrack:
        return 'Not due yet';
      case CustomerStatus.dueSoon:
        return 'Due soon';
      case CustomerStatus.overdue:
        return 'Overdue';
      case CustomerStatus.brokenPromise:
        return 'Broke a promise';
    }
  }
}

/// "Due soon" means due within this many days.
const int dueSoonDays = 2;

/// Unpaid money of one customer that is past due date + grace days.
int overduePaisaOf(Customer customer, DateTime now, {required int graceDays}) {
  int sum = 0;
  for (final OpenCredit credit in customer.openCredits) {
    if (isPastDue(credit.dueDate, now, graceDays: graceDays)) {
      sum += credit.remainingPaisa;
    }
  }
  return sum;
}

/// The status dot for one customer.
CustomerStatus statusOf(
  Customer customer, {
  required DateTime now,
  required int graceDays,
  bool hasBrokenPromise = false,
}) {
  if (!customer.owesMoney) return CustomerStatus.cleared;
  if (hasBrokenPromise) return CustomerStatus.brokenPromise;
  if (overduePaisaOf(customer, now, graceDays: graceDays) > 0) {
    return CustomerStatus.overdue;
  }
  final DateTime? earliest = customer.earliestDueDate;
  if (earliest != null && daysBetween(now, earliest) <= dueSoonDays) {
    return CustomerStatus.dueSoon;
  }
  return CustomerStatus.onTrack;
}

/// The numbers on the home screen cards.
class PortfolioSummary {
  /// Everything customers owe (advances are not subtracted), in paisa.
  final int totalOutstandingPaisa;

  /// The part of it that is overdue, in paisa.
  final int overduePaisa;

  /// How many customers owe money.
  final int customersOwing;

  /// How many customers have something overdue.
  final int overdueCustomers;

  const PortfolioSummary({
    required this.totalOutstandingPaisa,
    required this.overduePaisa,
    required this.customersOwing,
    required this.overdueCustomers,
  });

  /// Adds up the cached numbers of all customers. No ledger is read, so
  /// this stays fast even with thousands of entries.
  factory PortfolioSummary.from(
    List<Customer> customers, {
    required DateTime now,
    required int graceDays,
  }) {
    int total = 0, overdue = 0, owing = 0, overdueCount = 0;
    for (final Customer c in customers) {
      if (!c.owesMoney) continue;
      owing++;
      total += c.balancePaisa;
      final int late = overduePaisaOf(c, now, graceDays: graceDays);
      if (late > 0) {
        overdue += late;
        overdueCount++;
      }
    }
    return PortfolioSummary(
      totalOutstandingPaisa: total,
      overduePaisa: overdue,
      customersOwing: owing,
      overdueCustomers: overdueCount,
    );
  }
}
