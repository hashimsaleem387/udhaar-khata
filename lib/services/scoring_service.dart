import 'dart:math' as math;

import '../models/scores.dart';
import 'customer_metrics.dart';

// Trust score, loyalty score, segment and suggested credit limit (D4).
// Simple, explainable rules (not black-box AI): every point is listed in
// the score's factors, so the screen can show WHY.

/// Fewer udhaar entries than this: "New", not enough history.
const int minCreditsForScore = 3;

/// 1.0 when `value` is at or below `good`, 0.0 at or above `bad`, and in
/// between on a straight line. (Lower is better, e.g. days to pay.)
double lowerIsBetter(num value, num good, num bad) {
  if (value <= good) return 1;
  if (value >= bad) return 0;
  return (bad - value) / (bad - good);
}

/// Rounds a share of the maximum points.
int _points(double share, int max) => (share.clamp(0, 1) * max).round();

String _percent(double rate) => '${(rate * 100).round()}%';

/// Trust score (0–100): will they pay back on time?
///
/// | On-time repayment | 30 | Promise-kept rate | 25 |
/// | Average days to pay | 15 | Oldest unpaid age | 15 |
/// | Payment regularity | 10 | Time with the shop | 5 |
/// Minus: broken promises in the last 90 days, moved promises, and a
/// balance over the credit limit. Without data, a factor gets half.
TrustScore trustScore(CustomerMetrics m) {
  if (m.creditEntryCount < minCreditsForScore) {
    return const TrustScore(
      score: 50,
      factors: [
        ScoreFactor(
          label: 'New customer',
          points: 50,
          maxPoints: 100,
          detail: 'Not enough history: fewer than 3 udhaar entries',
        ),
      ],
    );
  }
  final List<ScoreFactor> f = [];

  final double? onTime = m.onTimeRate;
  f.add(
    ScoreFactor(
      label: 'On-time repayment',
      points: _points(onTime ?? 0.5, 30),
      maxPoints: 30,
      detail: onTime == null
          ? 'Nothing due yet'
          : '${_percent(onTime)} of ${m.judgedCredits} udhaar paid on time',
    ),
  );

  final double? kept = m.promiseKeptRate;
  f.add(
    ScoreFactor(
      label: 'Promises kept',
      points: _points(kept ?? 0.5, 25),
      maxPoints: 25,
      detail: kept == null
          ? 'No promises yet'
          : '${_percent(kept)} of ${m.promisesResolved} promises',
    ),
  );

  final double? days = m.avgDaysToPay;
  f.add(
    ScoreFactor(
      label: 'Speed of paying',
      points: _points(days == null ? 0.5 : lowerIsBetter(days, 7, 60), 15),
      maxPoints: 15,
      detail: days == null
          ? 'Nothing paid off yet'
          : 'Pays back in ${days.round()} days on average',
    ),
  );

  final int? oldest = m.oldestUnpaidDays;
  f.add(
    ScoreFactor(
      label: 'Oldest unpaid udhaar',
      points: _points(oldest == null ? 1 : lowerIsBetter(oldest, 7, 90), 15),
      maxPoints: 15,
      detail: oldest == null ? 'Nothing unpaid' : '$oldest days old',
    ),
  );

  f.add(
    ScoreFactor(
      label: 'Regular payments',
      points: _points(
        m.paymentCount == 0 && !m.owesMoney
            ? 0.5
            : lowerIsBetter(m.longestSilenceDays, 30, 90),
        10,
      ),
      maxPoints: 10,
      detail: 'Longest time without paying: ${m.longestSilenceDays} days',
    ),
  );

  f.add(
    ScoreFactor(
      label: 'Time with the shop',
      points: _points(m.tenureDays / 365, 5),
      maxPoints: 5,
      detail: '${m.tenureDays} days',
    ),
  );

  // Penalties.
  if (m.brokenLast90Days > 0) {
    f.add(
      ScoreFactor(
        label: 'Broken promises (90 days)',
        points: -math.min(20, m.brokenLast90Days * 5),
        maxPoints: 0,
        detail: '${m.brokenLast90Days} broken · −5 each',
      ),
    );
  }
  if (m.rescheduleCount > 0) {
    f.add(
      ScoreFactor(
        label: 'Promises moved',
        points: -math.min(10, m.rescheduleCount * 2),
        maxPoints: 0,
        detail: '${m.rescheduleCount} times · −2 each',
      ),
    );
  }
  final double? use = m.limitUse;
  if (use != null && use > 1) {
    f.add(
      ScoreFactor(
        label: 'Over the credit limit',
        points: -10,
        maxPoints: 0,
        detail: 'Balance is ${_percent(use)} of the limit',
      ),
    );
  }

  final int score = f.fold(0, (sum, x) => sum + x.points).clamp(0, 100);
  return TrustScore(score: score, tier: TrustTier.of(score), factors: f);
}

/// Loyalty score (0–100): how valuable is the relationship?
/// Time with the shop 20 · visits per month 25 · last visit 20 ·
/// lifetime paid 25 (compared with your best customer) · staying active 10.
LoyaltyScore loyaltyScore(
  CustomerMetrics m, {
  required int maxLifetimePaidPaisa,
}) {
  if (m.entryCount < minCreditsForScore) {
    return const LoyaltyScore(
      score: 50,
      isNew: true,
      factors: [
        ScoreFactor(
          label: 'New customer',
          points: 50,
          maxPoints: 100,
          detail: 'Not enough history yet',
        ),
      ],
    );
  }
  final int? lastVisit = m.daysSinceLastActivity;
  final double paidShare = maxLifetimePaidPaisa <= 0
      ? 0
      : math.sqrt(m.lifetimePaidPaisa / maxLifetimePaidPaisa);
  final List<ScoreFactor> f = [
    ScoreFactor(
      label: 'Time with the shop',
      points: _points(m.tenureDays / 365, 20),
      maxPoints: 20,
      detail: '${m.tenureDays} days',
    ),
    ScoreFactor(
      label: 'Visits',
      points: _points(m.entriesPerMonth / 8, 25),
      maxPoints: 25,
      detail: '${m.entriesPerMonth.toStringAsFixed(1)} entries a month',
    ),
    ScoreFactor(
      label: 'Last visit',
      points: _points(
        lastVisit == null ? 0 : lowerIsBetter(lastVisit, 7, 60),
        20,
      ),
      maxPoints: 20,
      detail: lastVisit == null ? 'Never' : '$lastVisit days ago',
    ),
    ScoreFactor(
      label: 'Lifetime paid',
      points: _points(paidShare, 25),
      maxPoints: 25,
      detail: 'Compared with your best-paying customer',
    ),
    ScoreFactor(
      label: 'Stays active',
      points: _points(m.activeMonthShare, 10),
      maxPoints: 10,
      detail: 'Active in ${_percent(m.activeMonthShare)} of recent months',
    ),
  ];
  final int score = f.fold(0, (sum, x) => sum + x.points).clamp(0, 100);
  return LoyaltyScore(score: score, factors: f);
}

/// A score of this or more counts as "high" in the segment grid.
const int highScore = 60;

/// Loyalty × trust: Champions, Watch closely, Occasional good, Problem.
CustomerSegment segmentOf(TrustScore trust, LoyaltyScore loyalty) {
  if (trust.isNew || loyalty.isNew) return CustomerSegment.newCustomer;
  final bool loyal = loyalty.score >= highScore;
  final bool trusted = trust.score >= highScore;
  if (loyal && trusted) return CustomerSegment.champions;
  if (loyal) return CustomerSegment.watchClosely;
  if (trusted) return CustomerSegment.occasionalGood;
  return CustomerSegment.problem;
}

/// How much a tier multiplies the monthly repayment for the limit.
double tierLimitFactor(TrustTier tier) {
  switch (tier) {
    case TrustTier.a:
      return 1.5;
    case TrustTier.b:
      return 1.2;
    case TrustTier.c:
      return 1.0;
    case TrustTier.d:
      return 0.5;
    case TrustTier.e:
      return 0;
  }
}

/// Suggested credit limit = average monthly repayment over the last 3
/// months × the tier factor, rounded to Rs 100. Null for new customers.
int? suggestedLimitPaisa(CustomerMetrics m, TrustScore trust) {
  final TrustTier? tier = trust.tier;
  if (tier == null) return null;
  final double monthly = m.paidLast90DaysPaisa / 3;
  const int step = 10000; // Rs 100 in paisa
  return ((monthly * tierLimitFactor(tier)) / step).round() * step;
}

/// Everything scored for one customer.
class CustomerScores {
  final CustomerMetrics metrics;
  final TrustScore trust;
  final LoyaltyScore loyalty;
  final CustomerSegment segment;
  final int? suggestedLimitPaisa;

  const CustomerScores({
    required this.metrics,
    required this.trust,
    required this.loyalty,
    required this.segment,
    required this.suggestedLimitPaisa,
  });
}

/// Scores every customer. Loyalty compares lifetime paid with the best
/// customer, so all customers are scored together.
/// [mostEverPaid]: needed when [all] is not everyone.
Map<int, CustomerScores> scoreAll(
  List<CustomerMetrics> all, {
  int? mostEverPaid,
}) {
  final int maxPaid =
      mostEverPaid ??
      all.fold(
        0,
        (max, m) => m.lifetimePaidPaisa > max ? m.lifetimePaidPaisa : max,
      );
  return {
    for (final CustomerMetrics m in all) m.customerId: _score(m, maxPaid),
  };
}

CustomerScores _score(CustomerMetrics m, int maxPaid) {
  final TrustScore trust = trustScore(m);
  final LoyaltyScore loyalty = loyaltyScore(m, maxLifetimePaidPaisa: maxPaid);
  return CustomerScores(
    metrics: m,
    trust: trust,
    loyalty: loyalty,
    segment: segmentOf(trust, loyalty),
    suggestedLimitPaisa: suggestedLimitPaisa(m, trust),
  );
}
