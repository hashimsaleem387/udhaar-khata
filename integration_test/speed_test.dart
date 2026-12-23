import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_cache.dart';
import 'package:udhaar_khata/firebase_options.dart';
import 'package:udhaar_khata/main.dart' as app;
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/widgets/customer_tile.dart';

/// How fast is the app on a real phone, with a big made-up khata?
/// Run with tool/speed.sh (profile mode, separate test app).
///
/// The only thing sent to the real cloud is one read that the rules must
/// refuse: the time until "refused" is the time to reach the server.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  void report(String what, Object value) => debugPrint('SPEED $what = $value');

  // An installed app shows no test results: put a failure in the log.
  final previous = reportTestException;
  reportTestException = (details, name) {
    debugPrint('SPEED TestFailure: ${details.exception}');
    previous(details, name);
  };

  testWidgets(
    'speed with 500 customers and 10,000 entries',
    (tester) async {
      expect(
        await File('/proc/self/cmdline').readAsString(),
        contains('.e2e'),
        reason: 'never inside the real app',
      );

      // ---- The cloud, over the phone's real internet ----
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      for (int i = 1; i <= 2; i++) {
        final Stopwatch watch = Stopwatch()..start();
        String answer;
        try {
          await FirebaseFirestore.instance
              .doc('shops/speed-test-does-not-exist')
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 20));
          answer = 'read';
        } on FirebaseException catch (error) {
          answer = error.code;
        } catch (error) {
          answer = '${error.runtimeType}';
        }
        report(
          'cloud answer $i',
          '$answer after ${watch.elapsedMilliseconds} ms',
        );
      }

      await _fill();

      // ---- The app itself ----
      Future<int> until(bool Function() ready) async {
        final Stopwatch watch = Stopwatch()..start();
        while (!ready() && watch.elapsed < const Duration(seconds: 15)) {
          await tester.pump(const Duration(milliseconds: 4));
        }
        return watch.elapsedMilliseconds;
      }

      final Stopwatch opening = Stopwatch()..start();
      await app.main();
      // "Quick add" only shows once the customers are loaded.
      await until(() => find.text('Quick add').evaluate().isNotEmpty);
      report('main() to customer list', '${opening.elapsedMilliseconds} ms');
      await tester.pump(const Duration(seconds: 3)); // background start-up work

      // ---- Scrolling ----
      Future<void> scroll(String name, Finder list) async {
        final List<FrameTiming> frames = [];
        void collect(List<FrameTiming> more) => frames.addAll(more);
        WidgetsBinding.instance.addTimingsCallback(collect);
        for (int i = 0; i < 6; i++) {
          await tester.fling(list, Offset(0, i < 4 ? -500 : 500), 4000);
          await tester.pump(const Duration(milliseconds: 900));
        }
        await tester.pump(const Duration(seconds: 1));
        WidgetsBinding.instance.removeTimingsCallback(collect);
        int slow(Duration Function(FrameTiming) part) =>
            frames.where((f) => part(f).inMicroseconds > 16667).length;
        final List<int> build = [
          for (final f in frames) f.buildDuration.inMicroseconds,
        ]..sort();
        report(
          'scroll $name',
          '${frames.length} frames, slow build ${slow((f) => f.buildDuration)}, '
              'slow draw ${slow((f) => f.rasterDuration)}, build p90 '
              '${build[build.length * 9 ~/ 10] / 1000} ms, worst '
              '${build.last / 1000} ms',
        );
      }

      await scroll('home', find.byType(CustomScrollView).first);

      // ---- Saving an entry: from the tap until the form has closed ----
      await tester.tap(find.byType(CustomerTile).hitTestable().first);
      await until(() => find.text('Udhaar Diya').evaluate().isNotEmpty);
      await tester.pump(const Duration(seconds: 2));
      final List<int> saves = [];
      final List<int> settled = [];
      for (int i = 0; i < 5; i++) {
        await tester.tap(find.text('Udhaar Diya').last);
        await until(() => find.byType(EntryFormScreen).evaluate().isNotEmpty);
        await tester.pump(const Duration(milliseconds: 700));
        // (Typed straight into the box: the real keyboard is connected.)
        tester
                .widget<TextField>(
                  find
                      .descendant(
                        of: find.byType(EntryFormScreen),
                        matching: find.byType(TextField),
                      )
                      .first,
                )
                .controller!
                .text =
            '${111 + i}';
        await tester.pump(const Duration(milliseconds: 400));
        final Finder save = find.descendant(
          of: find.byType(EntryFormScreen),
          matching: find.text('Save'),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final Database db = await AppDatabase.instance.database;
        Future<int> count() async => Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM ledger_entries'),
        )!;
        final int before = await count();
        final Stopwatch watch = Stopwatch()..start();
        await tester.tap(save.last);
        final Finder anyway = find.text('Save anyway');
        while (await count() == before && watch.elapsedMilliseconds < 9000) {
          // The credit warning ("they are late"): reading it is not counted.
          if (anyway.evaluate().isNotEmpty) {
            watch.stop();
            await tester.pump(const Duration(milliseconds: 500));
            await tester.tap(anyway, warnIfMissed: false);
            watch.start();
            while (await count() == before &&
                watch.elapsedMilliseconds < 9000) {}
            break;
          }
        }
        saves.add(watch.elapsedMilliseconds);
        // The form is gone and the khata is back on the screen.
        await until(
          () =>
              find.byType(EntryFormScreen).evaluate().isEmpty &&
              find.text('Udhaar Diya').evaluate().isNotEmpty,
        );
        settled.add(watch.elapsedMilliseconds);
        await tester.pump(const Duration(seconds: 2));
      }
      report('entry stored in the phone (ms)', saves);
      report('form closed, khata shown (ms)', settled);

      // ---- The Customers tab ----
      await tester.pageBack();
      await tester.pump(const Duration(seconds: 1));
      await until(() => find.text('Customers').evaluate().isNotEmpty);
      await tester.tap(find.text('Customers').last);
      final int tab = await until(
        () => find
            .textContaining('Sample Customer')
            .hitTestable()
            .evaluate()
            .isNotEmpty,
      );
      report('Customers tab opens', '$tab ms');
      await tester.pump(const Duration(seconds: 1));
      await scroll(
        'customers',
        find
            .ancestor(
              of: find.textContaining('Sample Customer').hitTestable().first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      report('done', 'yes');
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

/// 500 made-up customers with 20 entries each (only once).
Future<void> _fill() async {
  final Database db = await AppDatabase.instance.database;
  final int have = Sqflite.firstIntValue(
    await db.rawQuery('SELECT COUNT(*) FROM customers'),
  )!;
  if (have >= 500) return;
  final DateTime now = DateTime.now();
  await db.transaction((txn) async {
    final Batch batch = txn.batch();
    for (int c = 1; c <= 500; c++) {
      batch.insert('customers', {
        'id': c,
        'name': 'Sample Customer $c',
        'phone': '+92300${(1000000 + c)}',
        'created_at': now.subtract(const Duration(days: 200)).toIso8601String(),
      });
      for (int e = 0; e < 20; e++) {
        final DateTime at = now.subtract(
          Duration(days: 190 - e * 9, hours: c % 12),
        );
        batch.insert('ledger_entries', {
          'customer_id': c,
          'type': e % 4 == 3 ? 'paymentReceived' : 'creditGiven',
          'amount_paisa': (100 + (c * 37 + e * 53) % 900) * 100,
          'note': 'Sample $e',
          'created_at': at.toIso8601String(),
          if (e % 4 != 3)
            'due_date': at.add(const Duration(days: 30)).toIso8601String(),
        });
      }
    }
    await batch.commit(noResult: true);
    await refreshAllCustomerCaches(txn);
  });
}
