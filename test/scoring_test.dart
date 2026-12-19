import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/models/scores.dart';
import 'package:udhaar_khata/services/customer_metrics.dart';
import 'package:udhaar_khata/services/scoring_service.dart';

/// Customer metrics, trust/loyalty scores, segments and suggested limits.
void main() {
  final DateTime now = DateTime(2026, 12, 20, 12);
  DateTime ago(int days) => now.subtract(Duration(days: days));

  Customer customer({int id = 1, int? limit}) => Customer(
    id: id,
    name: 'C$id',
    createdAt: DateTime(2025, 1, 1),
    creditLimitPaisa: limit,
  );

  LedgerEntry credit(int daysAgo, int paisa, {int dueAfter = 7}) => LedgerEntry(
    customerId: 1,
    type: EntryType.creditGiven,
    amountPaisa: paisa,
    createdAt: ago(daysAgo),
    dueDate: ago(daysAgo - dueAfter),
  );

  LedgerEntry payment(int daysAgo, int paisa) => LedgerEntry(
    customerId: 1,
    type: EntryType.paymentReceived,
    amountPaisa: paisa,
    createdAt: ago(daysAgo),
  );

  PaymentPromise promise(int daysAgo, PromiseStatus status, {int moved = 0}) =>
      PaymentPromise(
        customerId: 1,
        amountPaisa: 50000,
        promisedAt: ago(daysAgo),
        status: status,
        rescheduleCount: moved,
        createdAt: ago(daysAgo + 3),
      );

  CustomerMetrics metrics(
    List<LedgerEntry> entries, {
    List<PaymentPromise> promises = const [],
    int? limit,
  }) => computeMetrics(
    customer: customer(limit: limit),
    entries: entries,
    promises: promises,
    now: now,
    graceDays: 0,
  );

  // Rs 1,000 every 30 days for a year, each paid back 5 days later.
  final List<LedgerEntry> goodPayer = [
    for (int d = 360; d >= 30; d -= 30) ...[
      credit(d, 100000),
      payment(d - 5, 100000),
    ],
  ];

  // Rs 2,000 four times, 150 to 120 days ago, never paid.
  final List<LedgerEntry> badPayer = [
    for (int d = 150; d >= 120; d -= 10) credit(d, 200000),
  ];

  group('metrics', () {
    test('a good payer', () {
      final CustomerMetrics m = metrics(goodPayer);
      expect(m.balancePaisa, 0);
      expect(m.lifetimeCreditPaisa, 1200000);
      expect(m.lifetimePaidPaisa, 1200000);
      expect(m.maxBalancePaisa, 100000);
      expect(m.avgDaysToPay, 5);
      expect(m.onTimeRate, 1);
      expect(m.oldestUnpaidDays, isNull);
      expect(m.longestSilenceDays, 30);
      expect(m.paymentCount, 12);
      expect(m.paidLast90DaysPaisa, 300000); // 85, 55 and 25 days ago
      expect(m.tenureDays, 360);
      expect(m.creditEntryCount, 12);
    });

    test('a bad payer', () {
      final CustomerMetrics m = metrics(
        badPayer,
        limit: 500000,
        promises: [
          promise(100, PromiseStatus.broken),
          promise(60, PromiseStatus.broken, moved: 1),
          promise(30, PromiseStatus.broken),
        ],
      );
      expect(m.balancePaisa, 800000);
      expect(m.oldestUnpaidDays, 150);
      expect(m.onTimeRate, 0);
      expect(m.judgedCredits, 4);
      expect(m.avgDaysToPay, isNull);
      expect(m.promiseKeptRate, 0);
      expect(m.brokenPromises, 3);
      expect(m.brokenLast90Days, 2);
      expect(m.brokenInARow, 3);
      expect(m.rescheduleCount, 1);
      expect(m.longestSilenceDays, 150);
      expect(m.limitUse, 1.6);
      expect(m.balanceRising, isFalse); // nothing new in 30 days
    });

    test('partly kept promises count half', () {
      final CustomerMetrics m = metrics(
        goodPayer,
        promises: [
          promise(40, PromiseStatus.kept),
          promise(20, PromiseStatus.partiallyKept),
          promise(10, PromiseStatus.cancelled), // not counted
        ],
      );
      expect(m.promiseKeptRate, 0.75);
      expect(m.brokenInARow, 0);
    });

    test('deleted entries are ignored and a rising balance is seen', () {
      final CustomerMetrics m = metrics([
        credit(60, 100000),
        credit(10, 50000),
        LedgerEntry(
          customerId: 1,
          type: EntryType.creditGiven,
          amountPaisa: 999999,
          createdAt: ago(5),
          isDeleted: true,
        ),
      ]);
      expect(m.balancePaisa, 150000);
      expect(m.balance30DaysAgoPaisa, 100000);
      expect(m.balanceRising, isTrue);
    });
  });

  group('trust score', () {
    test('a good payer who keeps promises gets 100, tier A', () {
      final TrustScore s = trustScore(
        metrics(goodPayer, promises: [promise(40, PromiseStatus.kept)]),
      );
      expect(s.score, 100);
      expect(s.tier, TrustTier.a);
      expect(s.label, 'A · Trusted');
      // The "why": six factors whose points add up to the score.
      expect(s.factors, hasLength(6));
      expect(s.factors.fold(0, (sum, f) => sum + f.points), 100);
    });

    test('without any promises, that factor gets half (13 of 25)', () {
      final TrustScore s = trustScore(metrics(goodPayer));
      expect(s.score, 88);
      expect(s.factors[1].points, 13);
    });

    test('a bad payer gets tier E with penalties listed', () {
      final TrustScore s = trustScore(
        metrics(
          badPayer,
          limit: 500000,
          promises: [
            promise(60, PromiseStatus.broken, moved: 1),
            promise(30, PromiseStatus.broken),
          ],
        ),
      );
      expect(s.score, 0);
      expect(s.tier, TrustTier.e);
      expect(s.factors.where((f) => f.isPenalty), hasLength(3));
    });

    test('fewer than 3 udhaar entries = New, a neutral 50', () {
      final TrustScore s = trustScore(
        metrics([credit(10, 1000), credit(5, 1000)]),
      );
      expect(s.isNew, isTrue);
      expect(s.score, 50);
      expect(s.label, 'New');
    });

    test('tiers follow the score', () {
      expect(TrustTier.of(80), TrustTier.a);
      expect(TrustTier.of(79), TrustTier.b);
      expect(TrustTier.of(65), TrustTier.b);
      expect(TrustTier.of(64), TrustTier.c);
      expect(TrustTier.of(50), TrustTier.c);
      expect(TrustTier.of(49), TrustTier.d);
      expect(TrustTier.of(35), TrustTier.d);
      expect(TrustTier.of(34), TrustTier.e);
      expect(TrustTier.d.isRisky, isTrue);
      expect(TrustTier.c.isRisky, isFalse);
    });

    test('lowerIsBetter is a straight line between good and bad', () {
      expect(lowerIsBetter(5, 7, 60), 1);
      expect(lowerIsBetter(60, 7, 60), 0);
      expect(lowerIsBetter(33.5, 7, 60), 0.5);
    });
  });

  group('loyalty, segments and limits', () {
    test('a regular good payer is a Champion', () {
      final Map<int, CustomerScores> all = scoreAll([metrics(goodPayer)]);
      final CustomerScores s = all[1]!;
      expect(s.loyalty.score, greaterThanOrEqualTo(highScore));
      expect(s.segment, CustomerSegment.champions);
    });

    test('segments from loyalty x trust', () {
      const TrustScore high = TrustScore(score: 90, tier: TrustTier.a);
      const TrustScore low = TrustScore(score: 20, tier: TrustTier.e);
      const LoyaltyScore loyal = LoyaltyScore(score: 70);
      const LoyaltyScore rare = LoyaltyScore(score: 30);
      expect(segmentOf(high, loyal), CustomerSegment.champions);
      expect(segmentOf(low, loyal), CustomerSegment.watchClosely);
      expect(segmentOf(high, rare), CustomerSegment.occasionalGood);
      expect(segmentOf(low, rare), CustomerSegment.problem);
      expect(
        segmentOf(const TrustScore(score: 50), loyal),
        CustomerSegment.newCustomer,
      );
    });

    test('suggested limit = monthly repayment x tier factor', () {
      final CustomerMetrics m = metrics(goodPayer);
      // Rs 3,000 paid in 90 days = Rs 1,000 a month, × 1.5 for tier A.
      expect(suggestedLimitPaisa(m, trustScore(m)), 150000);
      expect(
        suggestedLimitPaisa(m, const TrustScore(score: 20, tier: TrustTier.e)),
        0,
      );
      expect(suggestedLimitPaisa(m, const TrustScore(score: 50)), isNull);
    });
  });
}
