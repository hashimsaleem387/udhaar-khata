import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/activity_log_repository.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/data_changes.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/promise_repository.dart';
import 'package:udhaar_khata/data/schema.dart';
import 'package:udhaar_khata/data/settings_repository.dart';
import 'package:udhaar_khata/data/sync_store.dart';
import 'package:udhaar_khata/data/template_repository.dart';
import 'package:udhaar_khata/models/activity_log_entry.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';

/// Tests with a REAL SQLite database on the computer (sqflite_common_ffi),
/// so we can prove that upgrading keeps all old data, and that the
/// repositories keep balances and the activity log correct.
void main() {
  late Directory tempDir;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    // A fresh, empty folder for each test's database file.
    tempDir = Directory.systemTemp.createTempSync('udhaar_test_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  /// Opens the app's database (current version) at a test file.
  AppDatabase openAppDb(String name) => AppDatabase(
    factoryOverride: databaseFactoryFfi,
    pathOverride: join(tempDir.path, name),
  );

  group('upgrade from version 1', () {
    /// Makes a database exactly like the old app (version 1) did.
    Future<void> createVersion1(String path) async {
      final Database db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE customers (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL, phone TEXT, created_at TEXT NOT NULL)
            ''');
            await db.execute('''
              CREATE TABLE transactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                customer_id INTEGER NOT NULL
                  REFERENCES customers(id) ON DELETE CASCADE,
                type TEXT NOT NULL CHECK (type IN ('gave', 'got')),
                amount INTEGER NOT NULL CHECK (amount > 0),
                date TEXT NOT NULL, note TEXT)
            ''');
            await db.execute(
              'CREATE INDEX idx_transactions_customer '
              'ON transactions(customer_id)',
            );
          },
        ),
      );

      // Zahid: Rs 1,000 + Rs 500 udhaar, paid Rs 300 -> owes Rs 1,200.
      await db.insert('customers', {
        'name': 'Zahid Khan',
        'phone': '0300-1234567',
        'created_at': '2026-12-01T09:00:00.000',
      });
      // Mehr: no phone, no entries.
      await db.insert('customers', {
        'name': 'Mehr Bibi',
        'phone': null,
        'created_at': '2026-12-02T09:00:00.000',
      });
      for (final row in [
        {'type': 'gave', 'amount': 1000, 'date': '2026-12-01', 'note': 'Atta'},
        {'type': 'gave', 'amount': 500, 'date': '2026-12-05', 'note': null},
        {'type': 'got', 'amount': 300, 'date': '2026-12-06', 'note': null},
      ]) {
        await db.insert('transactions', {'customer_id': 1, ...row});
      }
      await db.close();
    }

    test('keeps every customer and entry, in paisa', () async {
      final String path = join(tempDir.path, 'old.db');
      await createVersion1(path);

      final AppDatabase appDb = openAppDb('old.db');
      final customers = CustomerRepository(appDb);
      final ledger = LedgerRepository(appDb);

      // Customers survive, with the phone in the new saved format.
      final List<Customer> all = await customers.getCustomers();
      expect(all.map((c) => c.name), ['Mehr Bibi', 'Zahid Khan']);
      final Customer zahid = all.last;
      expect(zahid.phone, '+923001234567');
      expect(all.first.phone, isNull);
      expect(zahid.isArchived, isFalse);
      expect(zahid.remindersEnabled, isTrue);

      // The cached balance: (1000 + 500 - 300) rupees = 120000 paisa.
      expect(zahid.balancePaisa, 120000);
      expect(all.first.balancePaisa, 0);

      // Entries: same ids, new type names, x100, the day at 12:00.
      final List<LedgerEntry> entries = await ledger.getEntries(zahid.id!);
      expect(entries.length, 3);
      final LedgerEntry atta = entries.firstWhere((e) => e.id == 1);
      expect(atta.type, EntryType.creditGiven);
      expect(atta.amountPaisa, 100000);
      expect(atta.note, 'Atta');
      expect(atta.createdAt, DateTime(2026, 12, 1, 12));
      expect(atta.dueDate, DateTime(2026, 12, 8)); // 7 days later
      final LedgerEntry paid = entries.firstWhere((e) => e.id == 3);
      expect(paid.type, EntryType.paymentReceived);
      expect(paid.amountPaisa, 30000);
      expect(paid.dueDate, isNull);

      // FIFO: the Rs 300 payment went to the 1 Dec udhaar, so the
      // oldest unpaid udhaar is still 1 Dec.
      expect(zahid.oldestUnpaidAt, DateTime(2026, 12, 1, 12));
      expect(zahid.lastPaymentAt, DateTime(2026, 12, 6, 12));

      // Open udhaar with due dates: Rs 700 left of 1 Dec (due 8 Dec)
      // and all Rs 500 of 5 Dec (due 12 Dec).
      expect(zahid.openCredits.map((c) => (c.dueDate, c.remainingPaisa)), [
        (DateTime(2026, 12, 8), 70000),
        (DateTime(2026, 12, 12), 50000),
      ]);

      // New ids continue after the old ones.
      final int newId = await ledger.addEntry(
        LedgerEntry(
          customerId: zahid.id!,
          type: EntryType.paymentReceived,
          amountPaisa: 20000,
          createdAt: DateTime(2026, 12, 7),
        ),
      );
      expect(newId, 4);

      // The old table is gone, the templates exist, the upgrade is logged.
      final Database db = await appDb.database;
      expect(await db.getVersion(), schemaVersion);
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      expect(tables.map((t) => t['name']), isNot(contains('transactions')));
      expect(await TemplateRepository(appDb).getTemplates(), hasLength(7));
      final log = await db.query(
        'activity_log',
        where: 'action = ?',
        whereArgs: [ActivityAction.databaseUpgrade],
      );
      expect(log, hasLength(1));

      await appDb.close();
    });

    test('opening the upgraded database again changes nothing', () async {
      final String path = join(tempDir.path, 'old.db');
      await createVersion1(path);

      final AppDatabase first = openAppDb('old.db');
      final before = await CustomerRepository(first).getCustomers();
      await first.close();

      final AppDatabase second = openAppDb('old.db');
      final after = await CustomerRepository(second).getCustomers();
      expect(
        after.map((c) => c.balancePaisa),
        before.map((c) => c.balancePaisa),
      );
      expect(await TemplateRepository(second).getTemplates(), hasLength(7));
      await second.close();
    });
  });

  test('upgrade from version 2 fills in the open udhaar', () async {
    // Make a current database with data, then turn it back into a
    // version 2 database: remove the version 3 column, set version 2.
    final AppDatabase current = openAppDb('v2.db');
    final int id = await CustomerRepository(
      current,
    ).insertCustomer(Customer(name: 'Bilal', createdAt: DateTime(2026, 12, 1)));
    await LedgerRepository(current).addEntry(
      LedgerEntry(
        customerId: id,
        type: EntryType.creditGiven,
        amountPaisa: 50000,
        createdAt: DateTime(2026, 12, 2),
      ),
    );
    final Database raw = await current.database;
    await raw.execute('ALTER TABLE customers DROP COLUMN open_credits');
    await _removeVersion4(raw);
    await raw.setVersion(2);
    await current.close();

    // Opening it again runs the 2 -> 3 -> 4 upgrades.
    final AppDatabase upgraded = openAppDb('v2.db');
    final Customer bilal = (await CustomerRepository(
      upgraded,
    ).getCustomer(id))!;
    expect(bilal.balancePaisa, 50000);
    expect(bilal.openCredits.single.remainingPaisa, 50000);
    expect(bilal.openCredits.single.dueDate, DateTime(2026, 12, 9));
    expect(await (await upgraded.database).getVersion(), schemaVersion);
    await upgraded.close();
  });

  test('upgrade from version 3 links reminders to promises', () async {
    // A version 3 database (like the phone has now) with one reminder.
    final AppDatabase current = openAppDb('v3.db');
    final int id = await CustomerRepository(
      current,
    ).insertCustomer(Customer(name: 'Bilal', createdAt: DateTime(2026, 12, 1)));
    final Database raw = await current.database;
    await _removeVersion4(raw);
    await raw.insert('reminders', {
      'customer_id': id,
      'scheduled_at': DateTime(2026, 12, 20).toIso8601String(),
      'channel': 'whatsapp',
      'rendered_message': 'Hello',
      'kind': 'manual',
      'status': 'scheduled',
    });
    await raw.setVersion(3);
    await current.close();

    // Opening it again runs the 3 -> 4 upgrade: the reminder is kept,
    // with no promise yet.
    final AppDatabase upgraded = openAppDb('v3.db');
    final Database db = await upgraded.database;
    expect(await db.getVersion(), schemaVersion);
    final List<Map<String, Object?>> rows = await db.query('reminders');
    expect(rows.single['rendered_message'], 'Hello');
    expect(rows.single['promise_id'], isNull);
    await upgraded.close();
  });

  test(
    'upgrade from version 5 gives every row a uid and a first version',
    () async {
      final AppDatabase current = openAppDb('v5.db');
      final int id = await CustomerRepository(current).insertCustomer(
        Customer(name: 'Bilal', createdAt: DateTime(2026, 12, 1)),
      );
      await LedgerRepository(current).addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.creditGiven,
          amountPaisa: 50000,
          createdAt: DateTime(2026, 12, 2, 10),
        ),
      );
      final Database raw = await current.database;
      await _removeVersion6(raw);
      await raw.setVersion(5);
      await current.close();

      final AppDatabase upgraded = openAppDb('v5.db');
      final Database db = await upgraded.database;
      expect(await db.getVersion(), schemaVersion);
      final Map<String, Object?> entry = (await db.query(
        'ledger_entries',
      )).single;
      expect(entry['uid'], isNotNull);
      expect((await db.query('customers')).single['uid'], isNotNull);
      expect((await db.query('customers')).single['balance_paisa'], 50000);

      // The first sync run turns the old entry into its first version.
      await SyncStore(upgraded).drainOutbox(inShop: false);
      final List<Map<String, Object?>> versions = await db.query(
        'entry_versions',
      );
      expect(versions.single['entry_uid'], entry['uid']);
      await upgraded.close();
    },
  );

  test('upgrade from version 4 adds rule keys, one per rule', () async {
    // A version 4 database (Phase 5) with one planned reminder.
    final AppDatabase current = openAppDb('v4.db');
    final int id = await CustomerRepository(
      current,
    ).insertCustomer(Customer(name: 'Bilal', createdAt: DateTime(2026, 12, 1)));
    final Database raw = await current.database;
    await _removeVersion5(raw);
    await raw.insert('reminders', {
      'customer_id': id,
      'scheduled_at': DateTime(2026, 12, 20).toIso8601String(),
      'channel': 'whatsapp',
      'rendered_message': 'Hello',
      'kind': 'manual',
      'status': 'scheduled',
    });
    await raw.setVersion(4);
    await current.close();

    // Opening it again runs 4 -> 5: the reminder is kept, without a key.
    final AppDatabase upgraded = openAppDb('v4.db');
    final Database db = await upgraded.database;
    expect(await db.getVersion(), schemaVersion);
    final List<Map<String, Object?>> rows = await db.query('reminders');
    expect(rows.single['rendered_message'], 'Hello');
    expect(rows.single['rule_key'], isNull);

    // The same rule key twice for one customer is refused.
    Map<String, Object?> auto(String key) => {
      'customer_id': id,
      'scheduled_at': DateTime(2026, 12, 21).toIso8601String(),
      'channel': 'whatsapp',
      'rendered_message': 'Auto',
      'kind': 'overdue',
      'status': 'scheduled',
      'rule_key': key,
    };
    await db.insert('reminders', auto('overdue:2026-12-10:3'));
    await expectLater(
      db.insert('reminders', auto('overdue:2026-12-10:3')),
      throwsA(isA<DatabaseException>()),
    );
    await upgraded.close();
  });

  group('repositories on a new database', () {
    late AppDatabase appDb;
    late CustomerRepository customers;
    late LedgerRepository ledger;
    late int ali;

    setUp(() async {
      appDb = openAppDb('new.db');
      customers = CustomerRepository(appDb);
      ledger = LedgerRepository(appDb);
      ali = await customers.insertCustomer(
        Customer(
          name: 'Ali Raza',
          phone: '+923451234567',
          createdAt: DateTime(2026, 12, 1),
        ),
      );
    });

    tearDown(() => appDb.close());

    Future<Customer> reload() async => (await customers.getCustomer(ali))!;

    LedgerEntry credit(int paisa, DateTime when) => LedgerEntry(
      customerId: ali,
      type: EntryType.creditGiven,
      amountPaisa: paisa,
      createdAt: when,
    );

    test('a new database starts with the default templates', () async {
      expect(await TemplateRepository(appDb).getTemplates(), hasLength(7));
    });

    test('adding entries updates the cached balance', () async {
      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2)));
      await ledger.addEntry(
        LedgerEntry(
          customerId: ali,
          type: EntryType.paymentReceived,
          amountPaisa: 20000,
          createdAt: DateTime(2026, 12, 3),
        ),
      );
      final Customer c = await reload();
      expect(c.balancePaisa, 30000);
      expect(c.lastPaymentAt, DateTime(2026, 12, 3));
    });

    test('udhaar gets a due date from the settings', () async {
      await SettingsRepository(
        appDb,
      ).save(const AppSettings(globalDefaultDueDays: 10));
      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2, 15)));
      final LedgerEntry saved = (await ledger.getEntries(ali)).single;
      expect(saved.dueDate, DateTime(2026, 12, 12));

      // A customer's own setting wins over the shop default.
      final Customer c = await reload();
      await customers.updateCustomer(c.copyWith(defaultDueDays: () => 3));
      await ledger.addEntry(credit(10000, DateTime(2026, 12, 4)));
      final LedgerEntry second = (await ledger.getEntries(ali)).first;
      expect(second.dueDate, DateTime(2026, 12, 7));
    });

    test('delete hides the entry, undo brings it back, both logged', () async {
      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2)));
      final LedgerEntry entry = (await ledger.getEntries(ali)).single;

      await ledger.deleteEntry(entry, reason: 'wrong customer');
      expect(await ledger.getEntries(ali), isEmpty);
      expect(await ledger.getEntries(ali, includeDeleted: true), hasLength(1));
      expect((await reload()).balancePaisa, 0);

      await ledger.restoreEntry(entry);
      expect(await ledger.getEntries(ali), hasLength(1));
      expect((await reload()).balancePaisa, 50000);

      final actions = (await ActivityLogRepository(
        appDb,
      ).getForCustomer(ali)).map((l) => l.action);
      expect(actions, [
        ActivityAction.entryRestore,
        ActivityAction.entryDelete,
        ActivityAction.entryCreate,
        ActivityAction.customerCreate,
      ]);
    });

    test('editing an entry saves the reason and the old value', () async {
      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2)));
      final LedgerEntry entry = (await ledger.getEntries(ali)).single;

      await ledger.editEntry(
        entry.copyWith(amountPaisa: 45000),
        reason: 'typed 500 instead of 450',
      );
      final LedgerEntry edited = (await ledger.getEntries(ali)).single;
      expect(edited.amountPaisa, 45000);
      expect(edited.editReason, 'typed 500 instead of 450');
      expect(edited.editedAt, isNotNull);
      expect((await reload()).balancePaisa, 45000);

      final ActivityLogEntry log = (await ActivityLogRepository(
        appDb,
      ).getForCustomer(ali)).first;
      expect(log.action, ActivityAction.entryEdit);
      expect(log.oldValue, contains('"amount_paisa":50000'));
      expect(log.newValue, contains('"amount_paisa":45000'));
    });

    test('archive hides a customer; unarchive brings them back', () async {
      await customers.archiveCustomer(ali);
      expect(await customers.getCustomers(), isEmpty);
      expect(await customers.getCustomers(archived: true), hasLength(1));

      await customers.unarchiveCustomer(ali);
      expect(await customers.getCustomers(), hasLength(1));
    });

    test('permanent delete removes the entries but keeps the log', () async {
      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2)));
      await customers.deleteCustomerPermanently(ali);

      expect(await customers.getCustomer(ali), isNull);
      expect(await ledger.getEntries(ali, includeDeleted: true), isEmpty);
      final log = await ActivityLogRepository(appDb).getForCustomer(ali);
      expect(log.first.action, ActivityAction.customerDelete);
      expect(log.first.oldValue, contains('Ali Raza'));
    });

    test('duplicate name and phone checks', () async {
      expect(await customers.nameExists('ali raza'), isTrue);
      expect(await customers.nameExists('ali raza', exceptId: ali), isFalse);
      expect((await customers.findByPhone('+923451234567'))?.id, ali);
      expect(
        await customers.findByPhone('+923451234567', exceptId: ali),
        isNull,
      );
      expect(await customers.findByPhone('+923000000000'), isNull);
    });

    test('settings: defaults first, then what was saved', () async {
      final SettingsRepository settings = SettingsRepository(appDb);
      expect((await settings.load()).globalDefaultDueDays, 7);
      expect((await settings.load()).hideAmountsByDefault, isTrue);

      await settings.save(
        const AppSettings(shopName: 'Test Shop', hideAmountsByDefault: false),
      );
      final AppSettings loaded = await settings.load();
      expect(loaded.shopName, 'Test Shop');
      expect(loaded.hideAmountsByDefault, isFalse);
    });

    test('the database refuses a payment of 0 or less', () async {
      expect(
        () => ledger.addEntry(
          LedgerEntry(
            customerId: ali,
            type: EntryType.paymentReceived,
            amountPaisa: 0,
            createdAt: DateTime(2026, 12, 2),
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('moving udhaar to another day gives it a new due date', () async {
      await SettingsRepository(
        appDb,
      ).save(const AppSettings(globalDefaultDueDays: 7));
      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2, 12)));
      final LedgerEntry saved = (await ledger.getEntries(ali)).single;
      expect(saved.dueDate, DateTime(2026, 12, 9));

      // Same day, new amount: the due date stays.
      await ledger.editEntry(
        saved.copyWith(amountPaisa: 60000),
        reason: 'typo',
      );
      LedgerEntry edited = (await ledger.getEntries(ali)).single;
      expect(edited.dueDate, DateTime(2026, 12, 9));
      expect(edited.editReason, 'typo');

      // New day with the due date cleared (what the form does): worked
      // out again from the new day.
      await ledger.editEntry(
        edited.copyWith(
          createdAt: DateTime(2026, 12, 5, 12),
          dueDate: () => null,
        ),
        reason: 'wrong day',
      );
      edited = (await ledger.getEntries(ali)).single;
      expect(edited.dueDate, DateTime(2026, 12, 12));
      expect(
        (await reload()).openCredits.single.dueDate,
        DateTime(2026, 12, 12),
      );
    });

    test('every change tells the screens to reload', () async {
      int calls = 0;
      void count() => calls++;
      DataChanges.instance.addListener(count);
      addTearDown(() => DataChanges.instance.removeListener(count));

      await ledger.addEntry(credit(50000, DateTime(2026, 12, 2)));
      final LedgerEntry entry = (await ledger.getEntries(ali)).single;
      await ledger.deleteEntry(entry);
      await ledger.restoreEntry(entry);
      await customers.archiveCustomer(ali);
      await customers.unarchiveCustomer(ali);
      expect(calls, 5);
    });

    test('promise queries: due today and next pending', () async {
      final Database db = await appDb.database;
      Future<void> promise(DateTime at, String status, int paisa) =>
          db.insert('payment_promises', {
            'customer_id': ali,
            'amount_paisa': paisa,
            'promised_at': at.toIso8601String(),
            'status': status,
            'created_at': DateTime(2026, 12, 1).toIso8601String(),
          });
      await promise(DateTime(2026, 12, 25, 18), 'pending', 30000);
      await promise(DateTime(2026, 12, 19, 10), 'pending', 20000);
      await promise(DateTime(2026, 12, 19, 11), 'kept', 10000);

      final PromiseRepository promises = PromiseRepository(appDb);
      expect(await promises.customerIdsWithPendingOn(DateTime(2026, 12, 19)), {
        ali,
      });
      expect(
        await promises.customerIdsWithPendingOn(DateTime(2026, 12, 20)),
        isEmpty,
      );
      expect(await promises.countPendingOn(DateTime(2026, 12, 19)), 1);
      // The soonest pending one, not the kept one.
      expect((await promises.nextPendingFor(ali))!.amountPaisa, 20000);
    });
  });
}

/// Turns a current database back into version 3: removes what
/// versions 5 and 4 added.
Future<void> _removeVersion4(Database db) async {
  await _removeVersion5(db);
  await db.execute('DROP INDEX idx_reminders_promise');
  await db.execute('ALTER TABLE reminders DROP COLUMN promise_id');
}

/// Turns a current database back into version 4: removes the reminders'
/// rule_key column and its index (added in version 5).
Future<void> _removeVersion5(Database db) async {
  await _removeVersion6(db);
  await db.execute('DROP INDEX idx_reminders_rule');
  await db.execute('ALTER TABLE reminders DROP COLUMN rule_key');
}

/// Takes a current database back to version 5: no sync tables, triggers
/// or sync columns.
Future<void> _removeVersion6(Database db) async {
  final List<Map<String, Object?>> triggers = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'trigger'",
  );
  for (final Map<String, Object?> t in triggers) {
    await db.execute('DROP TRIGGER ${t['name']}');
  }
  for (final String table in [
    'sync_control',
    'sync_outbox',
    'entry_versions',
    'sync_meta',
  ]) {
    await db.execute('DROP TABLE $table');
  }
  const Map<String, List<String>> columns = {
    'customers': ['uid', 'created_by', 'updated_by', 'updated_at'],
    'ledger_entries': [
      'uid',
      'created_by',
      'updated_by',
      'updated_at',
      'version_uid',
      'items',
    ],
    'payment_promises': ['uid', 'updated_by', 'updated_at'],
  };
  for (final MapEntry<String, List<String>> table in columns.entries) {
    await db.execute('DROP INDEX idx_${table.key}_uid');
    for (final String column in table.value) {
      await db.execute('ALTER TABLE ${table.key} DROP COLUMN $column');
    }
  }
}
