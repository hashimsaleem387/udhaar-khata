import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/backup_repository.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/schema.dart';
import 'package:udhaar_khata/data/settings_repository.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/services/backup_format.dart';

/// Backup files: the checks, and a full backup → restore on real SQLite.
void main() {
  group('checking a backup file', () {
    Map<String, Object?> valid() =>
        jsonDecode(
              encodeBackup(
                tables: {
                  'customers': [
                    {'id': 1, 'name': 'Ali'},
                  ],
                  'ledger_entries': [
                    {'id': 10, 'customer_id': 1, 'promise_id': 20},
                  ],
                  'payment_promises': [
                    {'id': 20, 'customer_id': 1, 'entry_id': 10},
                  ],
                  'app_settings': [
                    {'key': 'shopName', 'value': 'Kohasar Mart'},
                  ],
                },
                schemaVersion: schemaVersion,
                exportedAt: DateTime(2026, 12, 20, 18, 30),
              ),
            )
            as Map<String, Object?>;

    String text(Map<String, Object?> json) => jsonEncode(json);
    BackupSummary decode(String s) =>
        decodeBackup(s, currentSchemaVersion: schemaVersion);

    Matcher failsWith(String words) => throwsA(
      isA<BackupException>().having(
        (e) => e.message,
        'message',
        contains(words),
      ),
    );

    test('a good file is read, with a summary', () {
      final BackupSummary b = decode(text(valid()));
      expect(b.count('customers'), 1);
      expect(b.count('ledger_entries'), 1);
      expect(b.count('reminders'), 0); // missing tables are empty
      expect(b.exportedAt, DateTime(2026, 12, 20, 18, 30));
      expect(b.description, contains('1 customers, 1 entries'));
    });

    test('not JSON, or not our file', () {
      expect(() => decode('hello'), failsWith('not a backup file'));
      expect(() => decode('[1, 2]'), failsWith('not an Udhaar Khata'));
      expect(
        () => decode(text(valid()..['format'] = 'other')),
        failsWith('not an Udhaar Khata'),
      );
    });

    test('made by a newer app', () {
      expect(
        () => decode(text(valid()..['schemaVersion'] = schemaVersion + 1)),
        failsWith('newer app'),
      );
    });

    test('repeated ids or a broken link', () {
      final Map<String, Object?> twice = valid();
      ((twice['tables'] as Map)['customers'] as List).add({
        'id': 1,
        'name': 'Again',
      });
      expect(() => decode(text(twice)), failsWith('customers ids'));

      final Map<String, Object?> orphan = valid();
      ((orphan['tables'] as Map)['ledger_entries'] as List).add({
        'id': 11,
        'customer_id': 99,
      });
      expect(() => decode(text(orphan)), failsWith('missing customers'));
    });

    test('a row with a strange value', () {
      final Map<String, Object?> odd = valid();
      ((odd['tables'] as Map)['customers'] as List).add({
        'id': 2,
        'name': ['not', 'text'],
      });
      expect(() => decode(text(odd)), failsWith('customers row'));
    });

    test('backup reminder', () {
      final DateTime now = DateTime(2026, 12, 20);
      bool due(int days, DateTime? last, {bool data = true}) =>
          backupReminderDue(
            reminderDays: days,
            lastBackupAt: last,
            hasData: data,
            now: now,
          );
      expect(due(7, null), isTrue);
      expect(due(7, null, data: false), isFalse);
      expect(due(0, null), isFalse); // switched off
      expect(due(7, DateTime(2026, 12, 14)), isFalse); // 6 days
      expect(due(7, DateTime(2026, 12, 13)), isTrue); // 7 days
      expect(backupFileName(now), 'udhaar_khata_backup_2026-12-20.json');
    });
  });

  group('backup and restore on a real database', () {
    late Directory tempDir;
    late AppDatabase appDb;
    late BackupRepository backups;
    late CustomerRepository customers;
    late LedgerRepository ledger;

    setUpAll(sqfliteFfiInit);

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('udhaar_backup_');
      appDb = AppDatabase(
        factoryOverride: databaseFactoryFfi,
        pathOverride: join(tempDir.path, 'khata.db'),
      );
      backups = BackupRepository(appDb);
      customers = CustomerRepository(appDb);
      ledger = LedgerRepository(appDb);
    });

    tearDown(() async {
      await appDb.close();
      tempDir.deleteSync(recursive: true);
    });

    /// Ali with udhaar + a promise (they point at each other) and a payment.
    Future<int> addAli() async {
      final int ali = await customers.insertCustomer(
        Customer(
          name: 'Ali Raza',
          phone: '+923451234567',
          createdAt: DateTime(2026, 11, 1),
        ),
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
      await ledger.addEntry(
        LedgerEntry(
          customerId: ali,
          type: EntryType.paymentReceived,
          amountPaisa: 30000,
          createdAt: DateTime(2026, 12, 5, 10),
        ),
      );
      return ali;
    }

    test('restore brings back exactly what was backed up', () async {
      final int ali = await addAli();
      await SettingsRepository(
        appDb,
      ).save(const AppSettings(shopName: 'Test Shop'));
      final String json = await backups.exportJson(now: DateTime(2026, 12, 20));

      // Change things after the backup.
      await customers.insertCustomer(
        Customer(name: 'Later', createdAt: DateTime(2026, 12, 10)),
      );
      await ledger.addEntry(
        LedgerEntry(
          customerId: ali,
          type: EntryType.creditGiven,
          amountPaisa: 999900,
          createdAt: DateTime(2026, 12, 15, 10),
        ),
      );
      await SettingsRepository(
        appDb,
      ).save(const AppSettings(shopName: 'Changed'));

      await backups.restore(
        decodeBackup(json, currentSchemaVersion: schemaVersion),
      );

      final List<Customer> all = await customers.getCustomers();
      expect(all.map((c) => c.name), ['Ali Raza']);
      expect(all.single.balancePaisa, 70000); // cache worked out again
      expect(await ledger.getEntries(ali), hasLength(2));
      expect((await SettingsRepository(appDb).load()).shopName, 'Test Shop');

      // The restore is written in the log, and the old data was copied.
      final Database db = await appDb.database;
      final List<Map<String, Object?>> log = await db.query(
        'activity_log',
        where: 'action = ?',
        whereArgs: ['backup.restore'],
      );
      expect(log, hasLength(1));
      expect(
        File(
          join(tempDir.path, AppDatabase.beforeRestoreFileName),
        ).existsSync(),
        isTrue,
      );

      // New rows get new ids after the restored ones.
      final int next = await customers.insertCustomer(
        Customer(name: 'New', createdAt: DateTime(2026, 12, 21)),
      );
      expect(next, greaterThan(ali));
    });

    test('a restore that fails changes nothing', () async {
      await addAli();
      final Map<String, Object?> json =
          jsonDecode(await backups.exportJson()) as Map<String, Object?>;
      // A customer without a name breaks a NOT NULL rule half-way.
      ((json['tables'] as Map)['customers'] as List).add({'id': 500});
      final BackupSummary broken = decodeBackup(
        jsonEncode(json),
        currentSchemaVersion: schemaVersion,
      );

      await customers.insertCustomer(
        Customer(name: 'Still here', createdAt: DateTime(2026, 12, 10)),
      );
      await expectLater(backups.restore(broken), throwsA(anything));

      final List<Customer> all = await customers.getCustomers();
      expect(all.map((c) => c.name), ['Ali Raza', 'Still here']);
      expect(all.first.balancePaisa, 70000);
    });

    test('counts what is on the phone', () async {
      await addAli();
      final counts = await backups.currentCounts();
      expect(counts.customers, 1);
      expect(counts.entries, 2);
    });
  });
}
