import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/khata_registry.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';

/// Gives the app a real, empty SQLite khata in a temp folder for every
/// test in the file, inside the test's own clock.
void useTempKhata() {
  late Directory dir;
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    if (Platform.isAndroid) {
      // On a phone (integration_test/fixes_test.dart): only ever in the
      // separate test app, never in the real one with a real khata.
      final String app = File('/proc/self/cmdline').readAsStringSync();
      if (!app.contains('.e2e')) throw StateError('Not the test app: $app');
      return;
    }
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('udhaar_screen_');
    await databaseFactory.setDatabasesPath(dir.path);
    // Opened here: real files don't open inside a test's own clock.
    await AppDatabase.instance.database;
  });
  tearDown(() async {
    await AppDatabase.instance.close();
    await KhataRegistry.instance.close();
    dir.deleteSync(recursive: true);
  });
}

/// A customer saved in the khata.
Future<Customer> savedCustomer({String name = 'Ali', String? phone}) async {
  final int id = await CustomerRepository.instance.insertCustomer(
    Customer(name: name, phone: phone, createdAt: DateTime.now()),
  );
  return (await CustomerRepository.instance.getCustomer(id))!;
}

Future<LedgerEntry> savedEntry(
  Customer c,
  int rupees, {
  EntryType type = EntryType.creditGiven,
}) async {
  final LedgerEntry entry = LedgerEntry(
    customerId: c.id!,
    type: type,
    amountPaisa: rupees * 100,
    createdAt: DateTime.now(),
  );
  return entry.withId(await LedgerRepository.instance.addEntry(entry));
}

/// Makes every write to [table] fail, like a full or broken storage.
/// Returns how to make it work again.
Future<Future<void> Function()> breakTable(
  String table, {
  String message = 'broken',
}) async {
  final Database db = await AppDatabase.instance.database;
  for (final String verb in ['INSERT', 'UPDATE', 'DELETE']) {
    await db.execute(
      'CREATE TRIGGER break_${table}_$verb BEFORE $verb ON $table '
      "BEGIN SELECT RAISE(ABORT, '$message'); END",
    );
  }
  return () async {
    for (final String verb in ['INSERT', 'UPDATE', 'DELETE']) {
      await db.execute('DROP TRIGGER break_${table}_$verb');
    }
  };
}

/// Database work inside a widget test: it needs real time, which a
/// widget test only gives in `runAsync`.
Future<T> real<T>(WidgetTester tester, Future<T> Function() work) async =>
    (await tester.runAsync(work)) as T;

/// Lets taps finish: real time for the database, then a redraw.
Future<void> settle(WidgetTester tester, {int rounds = 12}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Opens [screen] on top of a home page (so it can close itself).
Future<void> openScreen(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => screen)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await settle(tester);
}
