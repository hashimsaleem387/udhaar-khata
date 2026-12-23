import '../core/utils/date_format.dart';
import '../models/analytics_input.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import '../models/scores.dart';
import 'action_lists.dart';
import 'analytics_period.dart';
import 'customer_metrics.dart';
import 'insights_service.dart';
import 'ledger_calculator.dart';
import 'scoring_service.dart';

// The Analytics tab's numbers (D1), plus the action lists (D2) and the
// insights (D5) from their own files. Pure functions: buildReport runs
// in the background with compute(), so the screen stays smooth.

/// Unpaid udhaar grouped by age (FIFO).
enum AgingBucket {
  days0to7(0, 7),
  days8to30(8, 30),
  days31to60(31, 60),
  days61to90(61, 90),
  days90plus(91, null);

  const AgingBucket(this.fromDays, this.toDays);
  final int fromDays;
  final int? toDays;

  String get label => toDays == null ? '90+ days' : '$fromDays–$toDays days';

  static AgingBucket of(int ageDays) {
    for (final AgingBucket b in values) {
      final int? to = b.toDays;
      if (to == null || ageDays <= to) return b;
    }
    return days90plus;
  }
}

/// One aging bucket: how much, and whose.
class AgingTotal {
  final AgingBucket bucket;
  final int amountPaisa;
  final Set<int> customerIds;

  const AgingTotal(this.bucket, this.amountPaisa, this.customerIds);
}

/// Credit given and collected in one month (for the trend chart).
class MonthTotals {
  /// The first day of the month.
  final DateTime month;
  final int givenPaisa;
  final int collectedPaisa;

  const MonthTotals(this.month, this.givenPaisa, this.collectedPaisa);
}

/// Everything on the Analytics tab.
class AnalyticsReport {
  final Period period;
  final DateTime now;

  /// Every (non-archived) customer by id, for the lists.
  final Map<int, Customer> customers;
  final Map<int, CustomerScores> scores;

  // ---- Portfolio (D1) ----
  final int totalOutstandingPaisa;
  final int overduePaisa;

  /// 90+ days old, plus everything owed by tier D/E customers.
  final int atRiskPaisa;
  final int givenPaisa;
  final int collectedPaisa;
  final int writtenOffPaisa;

  /// Dues at the start of the period.
  final int openingDuesPaisa;

  /// collected ÷ (opening dues + new credit) × 100. Null when both are 0.
  final double? collectionEfficiency;

  /// For udhaar fully paid in the period, weighted by amount.
  final double? avgDaysToRecover;
  final List<AgingTotal> aging;
  final List<MonthTotals> trend;

  /// Share of all dues held by the 5 biggest debtors (0 to 1).
  final double top5Share;
  final int top5Paisa;

  /// Expected in the next 7 / 30 days from promises.
  final int forecast7Paisa;
  final int forecast30Paisa;

  // ---- D2, D4, D5 ----
  final List<ActionList> actionLists;
  final Map<CustomerSegment, List<int>> segments;
  final List<Insight> insights;

  const AnalyticsReport({
    required this.period,
    required this.now,
    required this.customers,
    required this.scores,
    required this.totalOutstandingPaisa,
    required this.overduePaisa,
    required this.atRiskPaisa,
    required this.givenPaisa,
    required this.collectedPaisa,
    required this.writtenOffPaisa,
    required this.openingDuesPaisa,
    required this.collectionEfficiency,
    required this.avgDaysToRecover,
    required this.aging,
    required this.trend,
    required this.top5Share,
    required this.top5Paisa,
    required this.owingCount,
    required this.forecast7Paisa,
    required this.forecast30Paisa,
    required this.actionLists,
    required this.segments,
    required this.insights,
  });

  /// Given − collected − written off in the period.
  int get netChangePaisa => givenPaisa - collectedPaisa - writtenOffPaisa;

  /// How many customers owe money.
  final int owingCount;

  /// Concentration risk: the top 5 hold more than half of all dues. Only
  /// when more than 5 owe (with 5 or fewer, they always hold it all).
  bool get concentrationWarning => owingCount > 5 && top5Share > 0.5;
}

/// What buildReport needs (one object, so it can go through compute()).
class AnalyticsRequest {
  final AnalyticsInput input;
  final Period period;

  const AnalyticsRequest(this.input, this.period);
}

/// Scores every customer in the input.
Map<int, CustomerScores> scoreInput(AnalyticsInput input, {int? mostEverPaid}) {
  return scoreAll([
    for (final Customer c in input.customers)
      computeMetrics(
        customer: c,
        entries: input.entriesOf(c.id!),
        promises: input.promisesOf(c.id!),
        now: input.now,
        graceDays: input.settings.graceDays,
      ),
  ], mostEverPaid: mostEverPaid);
}

/// Sum of one entry type inside a period.
int sumInPeriod(Iterable<LedgerEntry> entries, EntryType type, Period period) {
  int sum = 0;
  for (final LedgerEntry e in entries) {
    if (e.type == type && !e.isDeleted && period.contains(e.createdAt)) {
      sum += e.amountPaisa;
    }
  }
  return sum;
}

/// The whole Analytics report. Runs in the background.
AnalyticsReport buildReport(AnalyticsRequest request) {
  final AnalyticsInput input = request.input;
  final Period period = request.period;
  final DateTime now = input.now;
  final int grace = input.settings.graceDays;
  final Map<int, CustomerScores> scores = scoreInput(input);

  int outstanding = 0, overdue = 0, atRisk = 0;
  int given = 0, collected = 0, writtenOff = 0, opening = 0;
  double recoverDays = 0;
  int recoverWeight = 0;
  final Map<AgingBucket, int> agingAmount = {};
  final Map<AgingBucket, Set<int>> agingWho = {};
  final List<int> balances = [];

  for (final Customer c in input.customers) {
    final int id = c.id!;
    final List<LedgerEntry> entries = input.entriesOf(id);
    final LedgerSummary summary = summarizeLedger(entries);
    final int balance = summary.balancePaisa;

    given += sumInPeriod(entries, EntryType.creditGiven, period);
    collected += sumInPeriod(entries, EntryType.paymentReceived, period);
    writtenOff += sumInPeriod(entries, EntryType.writeOff, period);
    final int openingBalance = balanceBefore(entries, period.start);
    if (openingBalance > 0) opening += openingBalance;

    for (final CreditAllocation credit in summary.credits) {
      final DateTime? cleared = credit.clearedAt;
      if (cleared != null && period.contains(cleared)) {
        recoverDays +=
            credit.originalPaisa * daysBetween(credit.createdAt, cleared);
        recoverWeight += credit.originalPaisa;
      }
    }

    if (balance <= 0) continue;
    outstanding += balance;
    balances.add(balance);
    overdue += summary.overduePaisa(now, graceDays: grace);

    final bool risky = scores[id]?.trust.tier?.isRisky ?? false;
    int old = 0;
    for (final CreditAllocation credit in summary.openCredits) {
      final AgingBucket bucket = AgingBucket.of(
        daysBetween(credit.createdAt, now),
      );
      agingAmount[bucket] = (agingAmount[bucket] ?? 0) + credit.remainingPaisa;
      (agingWho[bucket] ??= {}).add(id);
      if (bucket == AgingBucket.days90plus) old += credit.remainingPaisa;
    }
    atRisk += risky ? balance : old;
  }

  balances.sort((a, b) => b.compareTo(a));
  final int top5 = balances.take(5).fold(0, (sum, b) => sum + b);
  final int base = opening + given;
  final List<ActionList> actionLists = buildActionLists(input, scores);

  return AnalyticsReport(
    period: period,
    now: now,
    customers: {for (final Customer c in input.customers) c.id!: c},
    scores: scores,
    totalOutstandingPaisa: outstanding,
    overduePaisa: overdue,
    atRiskPaisa: atRisk,
    givenPaisa: given,
    collectedPaisa: collected,
    writtenOffPaisa: writtenOff,
    openingDuesPaisa: opening,
    collectionEfficiency: base == 0 ? null : collected / base * 100,
    avgDaysToRecover: recoverWeight == 0 ? null : recoverDays / recoverWeight,
    aging: [
      for (final AgingBucket b in AgingBucket.values)
        AgingTotal(b, agingAmount[b] ?? 0, agingWho[b] ?? const {}),
    ],
    trend: monthlyTrend(input, months: 6),
    top5Share: outstanding == 0 ? 0 : top5 / outstanding,
    top5Paisa: top5,
    owingCount: balances.length,
    forecast7Paisa: forecastPaisa(input, scores, days: 7),
    forecast30Paisa: forecastPaisa(input, scores, days: 30),
    actionLists: actionLists,
    segments: segmentGroups(scores),
    insights: buildInsights(input, scores, period, actionLists),
  );
}

/// Credit given vs collected for each of the last `months` months
/// (this month included), oldest first.
List<MonthTotals> monthlyTrend(AnalyticsInput input, {int months = 6}) {
  final DateTime now = input.now;
  return [
    for (int i = months - 1; i >= 0; i--)
      () {
        final DateTime start = DateTime(now.year, now.month - i);
        final Period p = Period(start, DateTime(start.year, start.month + 1));
        int given = 0, collected = 0;
        for (final List<LedgerEntry> entries in input.entries.values) {
          given += sumInPeriod(entries, EntryType.creditGiven, p);
          collected += sumInPeriod(entries, EntryType.paymentReceived, p);
        }
        return MonthTotals(start, given, collected);
      }(),
  ];
}

/// Expected money in the next `days` days: each pending promise in that
/// time × that customer's promise-kept rate (50% when unknown).
int forecastPaisa(
  AnalyticsInput input,
  Map<int, CustomerScores> scores, {
  required int days,
}) {
  final DateTime from = dateOnly(input.now);
  final DateTime to = from.add(Duration(days: days + 1));
  double sum = 0;
  input.promises.forEach((customerId, promises) {
    final double rate = scores[customerId]?.metrics.promiseKeptRate ?? 0.5;
    for (final PaymentPromise p in promises) {
      if (p.status != PromiseStatus.pending) continue;
      if (p.promisedAt.isBefore(from) || !p.promisedAt.isBefore(to)) continue;
      sum += p.amountPaisa * rate;
    }
  });
  return sum.round();
}

/// Customer ids in each loyalty × trust group (only customers who owe
/// money or had an entry in the last 6 months).
Map<CustomerSegment, List<int>> segmentGroups(Map<int, CustomerScores> scores) {
  final Map<CustomerSegment, List<int>> groups = {
    for (final CustomerSegment s in CustomerSegment.values) s: [],
  };
  scores.forEach((id, s) {
    final int? quiet = s.metrics.daysSinceLastActivity;
    if (!s.metrics.owesMoney && (quiet == null || quiet > 180)) return;
    groups[s.segment]!.add(id);
  });
  return groups;
}
