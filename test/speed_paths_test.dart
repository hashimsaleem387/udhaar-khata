import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/analytics_repository.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/auto_reminder_repository.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/data_changes.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/reload_on_change.dart';
import 'package:udhaar_khata/data/sync_store.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/analytics_service.dart';

/// The quick ways must give the same answers as the slow, simple ones.
void main() {
  sqfliteFfiInit();

  test('a big khata becoming history never blocks the screens', () async {
    final AppDatabase db = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final Database raw = await db.database;
    final String at = DateTime(2026, 12).toIso8601String();
    final Batch batch = raw.batch();
    for (int c = 1; c <= 100; c++) {
      batch.insert('customers', {
        'id': c,
        'name': 'Sample $c',
        'created_at': at,
      });
      for (int e = 0; e < 10; e++) {
        batch.insert('ledger_entries', {
          'customer_id': c,
          'type': 'creditGiven',
          'amount_paisa': 100 * (e + 1),
          'created_at': at,
        });
      }
    }
    await batch.commit(noResult: true);

    bool finished = false;
    int parts = 0;
    final Future<List<CloudWrite>> work = SyncStore(db)
        .drainOutbox(inShop: true, onPart: (_) => parts++)
        .whenComplete(() => finished = true);
    // Home asks for its list while that is going on.
    expect(await CustomerRepository(db).getCustomers(), hasLength(100));
    expect(finished, isFalse, reason: 'the list did not wait for it all');

    final List<CloudWrite> sent = await work;
    expect(parts, greaterThan(10));
    expect(sent, hasLength(1100), reason: '100 customers + 1000 entries');
    expect({for (final w in sent) '${w.collection}/${w.id}'}, hasLength(1100));
    expect(
      (await raw.rawQuery(
        'SELECT COUNT(DISTINCT entry_uid) AS n FROM entry_versions',
      )).single['n'],
      1000,
    );
    expect(await raw.query('sync_outbox'), isEmpty);
  });

  test(
    'one customer\'s scores are the same as when scoring everyone',
    () async {
      final AppDatabase db = AppDatabase(
        factoryOverride: databaseFactoryFfi,
        pathOverride: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      final DateTime now = DateTime(2026, 12, 23, 12);
      for (int c = 1; c <= 12; c++) {
        final int id = await CustomerRepository(db).insertCustomer(
          Customer(
            name: 'Sample $c',
            phone: '+9230012345${10 + c}',
            createdAt: now.subtract(const Duration(days: 200)),
          ),
        );
        for (int e = 0; e < c; e++) {
          await LedgerRepository(db).addEntry(
            LedgerEntry(
              customerId: id,
              type: e % 3 == 2
                  ? EntryType.paymentReceived
                  : EntryType.creditGiven,
              amountPaisa: (c * 700 + e * 1300) * 100,
              createdAt: now.subtract(Duration(days: 150 - e * 9)),
            ),
          );
        }
      }
      await CustomerRepository(db).archiveCustomer(12); // paid the most
      final AnalyticsRepository analytics = AnalyticsRepository(db);
      final all = scoreInput(await analytics.load(now: now));
      final int most = await analytics.mostEverPaid();
      expect(all, hasLength(11));
      for (final int id in all.keys) {
        final one = scoreInput(
          await analytics.load(now: now, customerId: id),
          mostEverPaid: most,
        )[id]!;
        expect(one.trust.score, all[id]!.trust.score);
        expect(one.loyalty.score, all[id]!.loyalty.score);
        expect(one.segment, all[id]!.segment);
        expect(one.suggestedLimitPaisa, all[id]!.suggestedLimitPaisa);
      }
      // The daily plan, for 30 days: planning twice on one day adds nothing,
      // and nobody ever has two unsent automatic reminders.
      final AutoReminderRepository reminders = AutoReminderRepository(db);
      int planned = 0;
      for (int d = 0; d < 30; d++) {
        final DateTime day = now.add(Duration(days: d));
        planned += await reminders.planToday(now: day);
        expect(await reminders.planToday(now: day), 0);
        final rows = await (await db.database).rawQuery(
          "SELECT customer_id FROM reminders WHERE status IN ('scheduled', "
          "'due') GROUP BY customer_id HAVING COUNT(*) > 1",
        );
        expect(rows, isEmpty);
      }
      expect(planned, greaterThan(10));
    },
  );

  testWidgets('a hidden screen reloads once, and only when shown', (
    tester,
  ) async {
    int loads = 0;
    Widget screen({required bool shown}) => TickerMode(
      enabled: shown,
      child: _Counter(onLoad: () => loads++),
    );
    await tester.pumpWidget(screen(shown: true));
    DataChanges.instance.notify();
    await tester.pump();
    expect(loads, 1);

    await tester.pumpWidget(screen(shown: false));
    for (int i = 0; i < 5; i++) {
      DataChanges.instance.notify();
      await tester.pump();
    }
    expect(loads, 1, reason: 'hidden: nothing is read');

    await tester.pumpWidget(screen(shown: true));
    await tester.pump();
    expect(loads, 2, reason: 'five changes, one reload');
  });
}

class _Counter extends StatefulWidget {
  final VoidCallback onLoad;
  const _Counter({required this.onLoad});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> with ReloadOnChange<_Counter> {
  @override
  Future<void> reload() async => widget.onLoad();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
