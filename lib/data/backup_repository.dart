import 'package:sqflite/sqflite.dart';

import '../models/activity_log_entry.dart';
import '../services/backup_format.dart';
import 'activity_log_repository.dart';
import 'app_database.dart';
import 'customer_cache.dart';
import 'schema.dart';

/// Makes a backup of every table, and restores one.
///
/// Restore REPLACES everything, so it is careful:
///   1. the file was already checked by `decodeBackup` (nothing changed yet),
///   2. a copy of the current database is saved first,
///   3. all the replacing happens in ONE transaction: if anything at all
///      goes wrong, nothing is changed.
class BackupRepository {
  BackupRepository(this._db);

  static final BackupRepository instance = BackupRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// Every table as backup JSON text.
  Future<String> exportJson({DateTime? now}) async {
    final Database db = await _db.database;
    final Map<String, List<Map<String, Object?>>> tables = {};
    for (final String table in backupTables) {
      tables[table] = await db.query(
        table,
        orderBy: table == 'app_settings' ? 'key' : 'id',
      );
    }
    return encodeBackup(
      tables: tables,
      schemaVersion: schemaVersion,
      exportedAt: now ?? DateTime.now(),
    );
  }

  /// How many customers and entries are on the phone now.
  Future<({int customers, int entries})> currentCounts() async {
    final Database db = await _db.database;
    final int customers =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM customers'),
        ) ??
        0;
    final int entries =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM ledger_entries'),
        ) ??
        0;
    return (customers: customers, entries: entries);
  }

  /// Replaces ALL data with the checked backup.
  Future<void> restore(BackupSummary backup) async {
    // A copy of what is here now, just in case.
    await _db.saveCopyAs(AppDatabase.beforeRestoreFileName);

    final Database db = await _db.database;
    await db.transaction((txn) async {
      // Entries and promises point at each other, so check the links
      // once at the end instead of after every row.
      await txn.execute('PRAGMA defer_foreign_keys = ON');

      for (final String table in backupTables.reversed) {
        await txn.delete(table);
      }
      // The old history goes too: the restored entries get a fresh
      // first version (made by the sync service from the outbox).
      await txn.delete('entry_versions');
      await txn.delete('sync_outbox');
      for (final String table in backupTables) {
        final Set<String> columns = await _columnsOf(txn, table);
        for (final Map<String, Object?> row in backup.tables[table]!) {
          // Only columns this app version knows (an older backup may
          // miss new ones: those get their defaults).
          await txn.insert(table, {
            for (final MapEntry<String, Object?> e in row.entries)
              if (columns.contains(e.key)) e.key: e.value,
          });
        }
      }

      final List<Map<String, Object?>> broken = await txn.rawQuery(
        'PRAGMA foreign_key_check',
      );
      if (broken.isNotEmpty) {
        // Throwing here undoes the whole transaction.
        throw const BackupException('The backup has broken links.');
      }

      // Balances are worked out again from the entries.
      await refreshAllCustomerCaches(txn);
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.backupRestore,
        newValue: {
          'exportedAt': backup.exportedAt?.toIso8601String(),
          'customers': backup.count('customers'),
          'entries': backup.count('ledger_entries'),
        },
      );
    });
  }

  static Future<Set<String>> _columnsOf(
    DatabaseExecutor db,
    String table,
  ) async {
    final List<Map<String, Object?>> info = await db.rawQuery(
      'PRAGMA table_info($table)',
    );
    return {for (final Map<String, Object?> c in info) c['name'] as String};
  }
}
