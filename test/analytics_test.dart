import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/analytics_repository.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/models/analytics_input.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/models/scores.dart';
import 'package:udhaar_khata/services/action_lists.dart';
import 'package:udhaar_khata/services/analytics_period.dart';
import 'package:udhaar_khata/services/analytics_service.dart';
import 'package:udhaar_khata/services/insights_service.dart';

/// The Analytics report: portfolio numbers, action lists and insights.
///
/// "Now" is 20 Dec 2026, noon. Four customers:
/// - 1 Ali: Rs 1,000 udhaar on 15 Nov, nothing paid since.
/// - 2 Bilal: Rs 500 on 15 Dec, paid Rs 200 on 18 Dec; promised the
///   rest today.
/// - 3 Chand: Rs 3,000 on 1 Aug, paid Rs 1,000 on 5 Dec; limit Rs 1,500;
///   broke a promise on 20 Nov.
/// - 4 Dawood: Rs 100 on 1 Oct, paid back on 3 Oct (settled).
void main() {
  final DateTime now = DateTime(2026, 12, 20, 12);

  Customer customer(int id, {int? limit}) => Customer(
    id: id,
    name: 'C$id',
    createdAt: DateTime(2026, 1, 1),
    creditLimitPaisa: limit,
  );

  LedgerEntry credit(int customerId, DateTime at, int paisa) => LedgerEntry(
    customerId: customerId,
    type: EntryType.creditGiven,
    amountPaisa: paisa,
    createdAt: at,
    dueDate: at.add(const Duration(days: 7)),
  );

  LedgerEntry payment(int customerId, DateTime at, int paisa) => LedgerEntry(
    customerId: customerId,
    type: EntryType.paymentReceived,
    amountPaisa: paisa,
    createdAt: at,
  );

  final AnalyticsInput input = AnalyticsInput(
    customers: [
      customer(1),
      customer(2),
      customer(3, limit: 150000),
      customer(4),
    ],
    entries: {
      1: [credit(1, DateTime(2026, 11, 15, 10), 100000)],
      2: [
        credit(2, DateTime(2026, 12, 15, 10), 50000),
        payment(2, DateTime(2026, 12, 18, 10), 20000),
      ],
      3: [
        credit(3, DateTime(2026, 8, 1, 10), 300000),
        payment(3, DateTime(2026, 12, 5, 10), 100000),
      ],
      4: [
        credit(4, DateTime(2026, 10, 1, 10), 10000),
        payment(4, DateTime(2026, 10, 3, 10), 10000),
      ],
    },
    promises: {
      2: [
        PaymentPromise(
          customerId: 2,
          amountPaisa: 30000,
          promisedAt: DateTime(2026, 12, 20, 18),
          createdAt: DateTime(2026, 12, 18),
        ),
      ],
      3: [
        PaymentPromise(
          customerId: 3,
          amountPaisa: 100000,
          promisedAt: DateTime(2026, 11, 20, 18),
          status: PromiseStatus.broken,
          createdAt: DateTime(2026, 11, 10),
        ),
      ],
    },
    settings: const AppSettings(graceDays: 0),
    now: now,
  );

  final Period thisMonth = periodFor(AnalyticsPeriod.thisMonth, now);
  final AnalyticsReport report = buildReport(
    AnalyticsRequest(input, thisMonth),
  );

  ActionList list(ActionListKind kind) =>
      report.actionLists.firstWhere((l) => l.kind == kind);

  group('periods', () {
    test('the choices', () {
      expect(thisMonth, Period(DateTime(2026, 12), DateTime(2026, 12, 21)));
      expect(
        periodFor(AnalyticsPeriod.lastMonth, now),
        Period(DateTime(2026, 11), DateTime(2026, 12)),
      );
      expect(
        periodFor(AnalyticsPeriod.threeMonths, now),
        Period(DateTime(2026, 10), DateTime(2026, 12, 21)),
      );
      expect(
        periodFor(AnalyticsPeriod.sixMonths, now),
        Period(DateTime(2026, 7), DateTime(2026, 12, 21)),
      );
      expect(
        periodFor(
          AnalyticsPeriod.custom,
          now,
          customStart: DateTime(2026, 12, 3, 15),
          customEnd: DateTime(2026, 12, 9),
        ),
        Period(DateTime(2026, 12, 3), DateTime(2026, 12, 10)),
      );
    });

    test('previous is the same number of days just before', () {
      final Period nov = Period(DateTime(2026, 11), DateTime(2026, 12));
      expect(nov.days, 30);
      expect(nov.previous(), Period(DateTime(2026, 10, 2), DateTime(2026, 11)));
    });

    test('January looks back into last year', () {
      final DateTime jan = DateTime(2027, 1, 10);
      expect(
        periodFor(AnalyticsPeriod.lastMonth, jan),
        Period(DateTime(2026, 12), DateTime(2027, 1)),
      );
    });
  });

  group('portfolio', () {
    test('outstanding, overdue and at risk', () {
      expect(report.totalOutstandingPaisa, 330000);
      // Ali (due 22 Nov) and Chand (due 8 Aug) are late.
      expect(report.overduePaisa, 300000);
      // Chand's Rs 2,000 is 90+ days old. Nobody is tier D/E yet (all New).
      expect(report.atRiskPaisa, 200000);
    });

    test('given vs collected in December', () {
      expect(report.givenPaisa, 50000);
      expect(report.collectedPaisa, 120000);
      expect(report.netChangePaisa, -70000);
      // Ali Rs 1,000 + Chand Rs 3,000 owed on 1 Dec.
      expect(report.openingDuesPaisa, 400000);
      // 1,200 ÷ (4,000 + 500) × 100
      expect(report.collectionEfficiency, closeTo(26.67, 0.01));
      // No udhaar was fully paid in December.
      expect(report.avgDaysToRecover, isNull);
    });

    test('days to recover for udhaar fully paid in the period', () {
      final AnalyticsReport october = buildReport(
        AnalyticsRequest(input, Period(DateTime(2026, 10), DateTime(2026, 11))),
      );
      expect(october.avgDaysToRecover, 2); // Dawood: 1 Oct → 3 Oct
      expect(october.collectionEfficiency, closeTo(3.23, 0.01));
    });

    test('aging buckets with amounts and customers', () {
      AgingTotal bucket(AgingBucket b) =>
          report.aging.firstWhere((t) => t.bucket == b);
      expect(bucket(AgingBucket.days0to7).amountPaisa, 30000);
      expect(bucket(AgingBucket.days0to7).customerIds, {2});
      expect(bucket(AgingBucket.days31to60).amountPaisa, 100000);
      expect(bucket(AgingBucket.days31to60).customerIds, {1});
      expect(bucket(AgingBucket.days90plus).amountPaisa, 200000);
      expect(bucket(AgingBucket.days8to30).amountPaisa, 0);
      expect(AgingBucket.of(7), AgingBucket.days0to7);
      expect(AgingBucket.of(8), AgingBucket.days8to30);
      expect(AgingBucket.of(90), AgingBucket.days61to90);
      expect(AgingBucket.of(91), AgingBucket.days90plus);
    });

    test('monthly trend, oldest month first', () {
      expect(report.trend, hasLength(6));
      expect(report.trend.first.month, DateTime(2026, 7));
      expect(report.trend[1].givenPaisa, 300000); // August
      expect(report.trend[3].givenPaisa, 10000); // October
      expect(report.trend[3].collectedPaisa, 10000);
      expect(report.trend.last.month, DateTime(2026, 12));
      expect(report.trend.last.collectedPaisa, 120000);
    });

    test('concentration and forecast', () {
      // Only 3 customers owe, so the top 5 hold everything: that is no
      // reason to warn.
      expect(report.top5Share, 1);
      expect(report.owingCount, 3);
      expect(report.concentrationWarning, isFalse);
      // Bilal promised Rs 300 today; with no history, 50% is expected.
      expect(report.forecast7Paisa, 15000);
      expect(report.forecast30Paisa, 15000);
    });
  });

  test('concentration warning with more than 5 customers owing', () {
    // 7 owe: five owe Rs 1,000 each, two owe Rs 100 each.
    final AnalyticsInput many = AnalyticsInput(
      customers: [for (int id = 1; id <= 7; id++) customer(id)],
      entries: {
        for (int id = 1; id <= 7; id++)
          id: [credit(id, DateTime(2026, 12, 10), id <= 5 ? 100000 : 10000)],
      },
      promises: const {},
      settings: const AppSettings(),
      now: now,
    );
    final AnalyticsReport r = buildReport(AnalyticsRequest(many, thisMonth));
    expect(r.owingCount, 7);
    expect(r.top5Share, closeTo(500000 / 520000, 0.0001));
    expect(r.concentrationWarning, isTrue);
  });

  group('action lists', () {
    test('who is on which list', () {
      expect(list(ActionListKind.promisesDue).customerIds, [2]);
      expect(list(ActionListKind.pastDue).customerIds, [3, 1]);
      expect(
        list(ActionListKind.pastDue).items.last.detail,
        startsWith('28 days overdue'),
      );
      expect(list(ActionListKind.brokenPromises).customerIds, [3]);
      expect(list(ActionListKind.paidNothing).customerIds, [1]);
      expect(list(ActionListKind.oldDues).customerIds, [3, 1]);
      expect(list(ActionListKind.oldDues).totalPaisa, 300000);
      expect(list(ActionListKind.disappearing).customerIds, [3, 1]);
      expect(list(ActionListKind.overLimit).customerIds, [3]);
    });

    test('the quiet-days setting moves people on and off the list', () {
      final AnalyticsInput strict = AnalyticsInput(
        customers: input.customers,
        entries: input.entries,
        promises: input.promises,
        settings: const AppSettings(disappearingAfterDays: 30),
        now: now,
      );
      final ActionList quiet = buildReport(
        AnalyticsRequest(strict, thisMonth),
      ).actionLists.firstWhere((l) => l.kind == ActionListKind.disappearing);
      expect(quiet.customerIds, [1]); // Chand came 15 days ago
    });
  });

  group('insights', () {
    test('ranked by money, at most 5', () {
      final List<String> texts = [
        for (final Insight i in report.insights) i.text,
      ];
      expect(texts, [
        "2 customers with dues haven't come for 15+ days (Rs 3,000).",
        'Rs 2,000 is more than 90 days old (1 customer).',
        '1 customer crossed 30 days this week (Rs 1,000).',
      ]);
      expect(report.insights.length, lessThanOrEqualTo(maxInsights));
    });

    test('broken promises in a row and collection change', () {
      final AnalyticsInput more = AnalyticsInput(
        customers: input.customers,
        entries: {
          ...input.entries,
          // Ali also paid Rs 1,000 in November (before this month).
          1: [
            credit(1, DateTime(2026, 11, 1, 10), 100000),
            payment(1, DateTime(2026, 11, 20, 10), 100000),
            credit(1, DateTime(2026, 11, 15, 10), 100000),
          ],
        },
        promises: {
          ...input.promises,
          3: [
            for (final int day in [1, 10, 20])
              PaymentPromise(
                customerId: 3,
                amountPaisa: 50000,
                promisedAt: DateTime(2026, 11, day),
                status: PromiseStatus.broken,
                createdAt: DateTime(2026, 10, 30),
              ),
          ],
        },
        settings: const AppSettings(),
        now: now,
      );
      final List<String> texts = [
        for (final Insight i in buildReport(
          AnalyticsRequest(more, thisMonth),
        ).insights)
          i.text,
      ];
      expect(
        texts,
        contains(
          'C3 has broken 3 promises in a row. Consider stopping credit.',
        ),
      );
      // Rs 1,200 in 20 Dec days vs Rs 1,000 in the 20 days before: +20%.
      expect(texts, contains('Collection is up 20% vs the 20 days before.'));
    });
  });

  group('segments', () {
    test('customers without history are New', () {
      // Dawood owes nothing but came 78 days ago (under 6 months): listed.
      expect(report.segments[CustomerSegment.newCustomer], [1, 2, 3, 4]);
      expect(report.segments[CustomerSegment.champions], isEmpty);
    });
  });

  group('reading from the database', () {
    late Directory tempDir;
    late AppDatabase appDb;

    setUpAll(sqfliteFfiInit);

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('udhaar_analytics_');
      appDb = AppDatabase(
        factoryOverride: databaseFactoryFfi,
        pathOverride: join(tempDir.path, 'analytics.db'),
      );
    });

    tearDown(() async {
      await appDb.close();
      tempDir.deleteSync(recursive: true);
    });

    test(
      'loads customers, live entries and promises; skips archived',
      () async {
        final CustomerRepository customers = CustomerRepository(appDb);
        final LedgerRepository ledger = LedgerRepository(appDb);
        final int ali = await customers.insertCustomer(
          Customer(name: 'Ali', createdAt: DateTime(2026, 11, 1)),
        );
        final int gone = await customers.insertCustomer(
          Customer(name: 'Gone', createdAt: DateTime(2026, 11, 1)),
        );
        await ledger.addEntry(
          LedgerEntry(
            customerId: ali,
            type: EntryType.creditGiven,
            amountPaisa: 100000,
            createdAt: DateTime(2026, 12, 1, 10),
          ),
          promise: PaymentPromise(
            customerId: ali,
            amountPaisa: 100000,
            promisedAt: DateTime(2026, 12, 25, 18),
            createdAt: DateTime(2026, 12, 1, 10),
          ),
        );
        final int deletedId = await ledger.addEntry(
          LedgerEntry(
            customerId: ali,
            type: EntryType.paymentReceived,
            amountPaisa: 5000,
            createdAt: DateTime(2026, 12, 2, 10),
          ),
        );
        final LedgerEntry deleted = (await ledger.getEntries(
          ali,
        )).firstWhere((e) => e.id == deletedId);
        await ledger.deleteEntry(deleted, reason: 'test');
        await ledger.addEntry(
          LedgerEntry(
            customerId: gone,
            type: EntryType.creditGiven,
            amountPaisa: 7000,
            createdAt: DateTime(2026, 12, 1, 10),
          ),
        );
        await customers.archiveCustomer(gone);

        final AnalyticsInput loaded = await AnalyticsRepository(
          appDb,
        ).load(now: now);
        expect(loaded.customers.map((c) => c.name), ['Ali']);
        expect(loaded.entriesOf(ali), hasLength(1));
        expect(loaded.promisesOf(ali), hasLength(1));
        expect(loaded.entriesOf(gone), isEmpty);

        final AnalyticsReport fromDb = buildReport(
          AnalyticsRequest(loaded, thisMonth),
        );
        expect(fromDb.totalOutstandingPaisa, 100000);
        expect(fromDb.forecast7Paisa, 50000);
      },
    );
  });
}
