import '../core/utils/date_format.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import 'ledger_calculator.dart';

// The numbers behind one customer's analytics and scores (D3).
// Pure functions: no database, no screens. Safe to run in the
// background with compute().

/// Everything we measure about one customer.
class CustomerMetrics {
  final int customerId;
  final int balancePaisa;

  /// Days since the oldest still-unpaid udhaar was given (FIFO).
  final int? oldestUnpaidDays;

  final int lifetimeCreditPaisa;
  final int lifetimePaidPaisa;
  final int writtenOffPaisa;

  /// The highest the balance has ever been.
  final int maxBalancePaisa;

  /// Average days from udhaar to fully paid, weighted by amount.
  /// Null when nothing has been paid off yet.
  final double? avgDaysToPay;

  /// Share of udhaar paid by its due date + grace days (0 to 1), out of
  /// the udhaar that is paid or already late. Null when none yet.
  final double? onTimeRate;

  /// How many udhaar `onTimeRate` was worked out from.
  final int judgedCredits;

  /// (kept + half of partly kept) ÷ promises resolved. Null when none.
  final double? promiseKeptRate;
  final int promisesResolved;
  final int brokenPromises;
  final int brokenLast90Days;

  /// How many of the latest resolved promises in a row were broken.
  final int brokenInARow;

  /// How many times their promises were moved to a new date.
  final int rescheduleCount;

  final DateTime? lastPaymentAt;
  final int? daysSinceLastPayment;
  final int paymentCount;

  /// Payments per month, over the last 3 months.
  final double paymentsPerMonth;

  /// The longest time without a payment, in days (including now, when
  /// they still owe).
  final int longestSilenceDays;

  /// Balance ÷ credit limit (1.0 = at the limit). Null without a limit.
  final double? limitUse;

  final int balance30DaysAgoPaisa;

  final int creditEntryCount;
  final int entryCount;

  /// Days since their first entry.
  final int tenureDays;

  final DateTime? lastActivityAt;
  final int? daysSinceLastActivity;

  /// Entries per month, over the last 6 months.
  final double entriesPerMonth;

  /// Share of months (up to the last 12) with at least one entry.
  final double activeMonthShare;

  /// Paid in the last 90 days (for the suggested credit limit).
  final int paidLast90DaysPaisa;

  const CustomerMetrics({
    required this.customerId,
    required this.balancePaisa,
    required this.oldestUnpaidDays,
    required this.lifetimeCreditPaisa,
    required this.lifetimePaidPaisa,
    required this.writtenOffPaisa,
    required this.maxBalancePaisa,
    required this.avgDaysToPay,
    required this.onTimeRate,
    required this.judgedCredits,
    required this.promiseKeptRate,
    required this.promisesResolved,
    required this.brokenPromises,
    required this.brokenLast90Days,
    required this.brokenInARow,
    required this.rescheduleCount,
    required this.lastPaymentAt,
    required this.daysSinceLastPayment,
    required this.paymentCount,
    required this.paymentsPerMonth,
    required this.longestSilenceDays,
    required this.limitUse,
    required this.balance30DaysAgoPaisa,
    required this.creditEntryCount,
    required this.entryCount,
    required this.tenureDays,
    required this.lastActivityAt,
    required this.daysSinceLastActivity,
    required this.entriesPerMonth,
    required this.activeMonthShare,
    required this.paidLast90DaysPaisa,
  });

  /// The balance went up over the last 30 days (a warning sign).
  bool get balanceRising => balancePaisa > balance30DaysAgoPaisa;

  bool get owesMoney => balancePaisa > 0;
}

/// The balance from entries made BEFORE `moment`.
int balanceBefore(List<LedgerEntry> entries, DateTime moment) {
  int sum = 0;
  for (final LedgerEntry e in entries) {
    if (!e.isDeleted && e.createdAt.isBefore(moment)) {
      sum += e.signedAmountPaisa;
    }
  }
  return sum;
}

/// Works out all the metrics for one customer.
CustomerMetrics computeMetrics({
  required Customer customer,
  required List<LedgerEntry> entries,
  required List<PaymentPromise> promises,
  required DateTime now,
  required int graceDays,
}) {
  final List<LedgerEntry> live = entries.where((e) => !e.isDeleted).toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final LedgerSummary summary = summarizeLedger(live);

  // Highest balance ever, walking through the history in order.
  int running = 0, maxBalance = 0;
  for (final LedgerEntry e in live) {
    running += e.signedAmountPaisa;
    if (running > maxBalance) maxBalance = running;
  }

  // How fast udhaar is paid back, and whether on time.
  double weightedDays = 0;
  int weight = 0, judged = 0, onTime = 0;
  for (final CreditAllocation c in summary.credits) {
    final DateTime? cleared = c.clearedAt;
    if (cleared != null) {
      weightedDays += c.originalPaisa * daysBetween(c.createdAt, cleared);
      weight += c.originalPaisa;
      judged++;
      if (daysBetween(c.dueDate, cleared) <= graceDays) onTime++;
    } else if (isPastDue(c.dueDate, now, graceDays: graceDays)) {
      judged++; // still unpaid and already late
    }
  }

  // Promises: kept, partly kept, broken (moved/cancelled don't count).
  final List<PaymentPromise> resolved =
      promises
          .where(
            (p) =>
                p.status == PromiseStatus.kept ||
                p.status == PromiseStatus.partiallyKept ||
                p.status == PromiseStatus.broken,
          )
          .toList()
        ..sort((a, b) => b.promisedAt.compareTo(a.promisedAt));
  double keptPoints = 0;
  int broken = 0, brokenRecent = 0;
  for (final PaymentPromise p in resolved) {
    if (p.status == PromiseStatus.kept) keptPoints += 1;
    if (p.status == PromiseStatus.partiallyKept) keptPoints += 0.5;
    if (p.status == PromiseStatus.broken) {
      broken++;
      if (daysBetween(p.promisedAt, now) <= 90) brokenRecent++;
    }
  }
  int inARow = 0;
  for (final PaymentPromise p in resolved) {
    if (p.status != PromiseStatus.broken) break;
    inARow++;
  }

  // Payments: how often, and the longest silence.
  final List<DateTime> payments = [
    for (final LedgerEntry e in live)
      if (e.type == EntryType.paymentReceived) e.createdAt,
  ];
  final DateTime ninetyDaysAgo = now.subtract(const Duration(days: 90));
  int paidRecent = 0, paymentsRecent = 0;
  for (final LedgerEntry e in live) {
    if (e.type == EntryType.paymentReceived &&
        e.createdAt.isAfter(ninetyDaysAgo)) {
      paidRecent += e.amountPaisa;
      paymentsRecent++;
    }
  }
  int longestSilence = 0;
  for (int i = 1; i < payments.length; i++) {
    final int gap = daysBetween(payments[i - 1], payments[i]);
    if (gap > longestSilence) longestSilence = gap;
  }
  if (summary.balancePaisa > 0) {
    // Still owing: the time since the last payment (or since the oldest
    // unpaid udhaar, if they never paid) counts as a silence too.
    final DateTime? since = payments.isEmpty
        ? summary.oldestUnpaidAt
        : payments.last;
    if (since != null) {
      final int open = daysBetween(since, now);
      if (open > longestSilence) longestSilence = open;
    }
  }

  // Visits: entries per month (last 6 months) and active months.
  final DateTime sixMonthsAgo = now.subtract(const Duration(days: 180));
  final int recentEntries = live
      .where((e) => e.createdAt.isAfter(sixMonthsAgo))
      .length;
  final DateTime? first = live.isEmpty ? null : live.first.createdAt;
  double activeShare = 0;
  if (first != null) {
    final int monthsSinceFirst =
        (now.year - first.year) * 12 + now.month - first.month + 1;
    final int span = monthsSinceFirst.clamp(1, 12);
    final Set<int> active = {};
    for (final LedgerEntry e in live) {
      final int monthsAgo =
          (now.year - e.createdAt.year) * 12 + now.month - e.createdAt.month;
      if (monthsAgo >= 0 && monthsAgo < span) active.add(monthsAgo);
    }
    activeShare = active.length / span;
  }

  final DateTime? oldest = summary.oldestUnpaidAt;
  final DateTime? lastPayment = summary.lastPaymentAt;
  final DateTime? lastActivity = summary.lastActivityAt;
  final int? limit = customer.creditLimitPaisa;
  return CustomerMetrics(
    customerId: customer.id!,
    balancePaisa: summary.balancePaisa,
    oldestUnpaidDays: oldest == null ? null : daysBetween(oldest, now),
    lifetimeCreditPaisa: summary.totalCreditPaisa,
    lifetimePaidPaisa: summary.totalPaidPaisa,
    writtenOffPaisa: summary.totalWrittenOffPaisa,
    maxBalancePaisa: maxBalance,
    avgDaysToPay: weight == 0 ? null : weightedDays / weight,
    onTimeRate: judged == 0 ? null : onTime / judged,
    judgedCredits: judged,
    promiseKeptRate: resolved.isEmpty ? null : keptPoints / resolved.length,
    promisesResolved: resolved.length,
    brokenPromises: broken,
    brokenLast90Days: brokenRecent,
    brokenInARow: inARow,
    rescheduleCount: promises.fold(0, (sum, p) => sum + p.rescheduleCount),
    lastPaymentAt: lastPayment,
    daysSinceLastPayment: lastPayment == null
        ? null
        : daysBetween(lastPayment, now),
    paymentCount: payments.length,
    paymentsPerMonth: paymentsRecent / 3,
    longestSilenceDays: longestSilence,
    limitUse: limit == null || limit <= 0 ? null : summary.balancePaisa / limit,
    balance30DaysAgoPaisa: balanceBefore(
      live,
      now.subtract(const Duration(days: 30)),
    ),
    creditEntryCount: live.where((e) => e.type == EntryType.creditGiven).length,
    entryCount: live.length,
    tenureDays: first == null ? 0 : daysBetween(first, now),
    lastActivityAt: lastActivity,
    daysSinceLastActivity: lastActivity == null
        ? null
        : daysBetween(lastActivity, now),
    entriesPerMonth: recentEntries / 6,
    activeMonthShare: activeShare,
    paidLast90DaysPaisa: paidRecent,
  );
}
