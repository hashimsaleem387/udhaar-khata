import 'package:sqflite/sqflite.dart';

import '../models/analytics_input.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import 'app_database.dart';
import 'settings_repository.dart';

/// Reads everything Analytics needs with three queries (customers,
/// entries, promises), instead of one query per customer.
class AnalyticsRepository {
  AnalyticsRepository(this._db);

  static final AnalyticsRepository instance = AnalyticsRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// Every customer that is not archived, with their entries (deleted
  /// ones left out) and promises.
  ///
  /// With [customerId]: only that customer (quick, also in a big khata).
  Future<AnalyticsInput> load({DateTime? now, int? customerId}) async {
    final Database db = await _db.database;
    final List<Object?> args = [?customerId];
    final String only = customerId == null ? '' : 'AND c.id = ?';
    final List<Customer> customers = (await db.query(
      'customers',
      where: 'is_archived = 0${customerId == null ? '' : ' AND id = ?'}',
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE',
    )).map(Customer.fromMap).toList();

    final Map<int, List<LedgerEntry>> entries = {};
    final List<Map<String, Object?>> entryRows = await db.rawQuery('''
      SELECT e.* FROM ledger_entries e
      JOIN customers c ON c.id = e.customer_id
      WHERE e.is_deleted = 0 AND c.is_archived = 0 $only
      ORDER BY e.created_at, e.id
    ''', args);
    for (final Map<String, Object?> row in entryRows) {
      final LedgerEntry e = LedgerEntry.fromMap(row);
      (entries[e.customerId] ??= []).add(e);
    }

    final Map<int, List<PaymentPromise>> promises = {};
    final List<Map<String, Object?>> promiseRows = await db.rawQuery('''
      SELECT p.* FROM payment_promises p
      JOIN customers c ON c.id = p.customer_id
      WHERE c.is_archived = 0 $only
      ORDER BY p.promised_at
    ''', args);
    for (final Map<String, Object?> row in promiseRows) {
      final PaymentPromise p = PaymentPromise.fromMap(row);
      (promises[p.customerId] ??= []).add(p);
    }

    final AppSettings settings = await SettingsRepository.loadFrom(db);
    return AnalyticsInput(
      customers: customers,
      entries: entries,
      promises: promises,
      settings: settings,
      now: now ?? DateTime.now(),
    );
  }

  /// The most any one customer ever paid (loyalty is measured against
  /// it). Added up inside SQLite, so no entries are read into the app.
  Future<int> mostEverPaid() async {
    final Database db = await _db.database;
    return Sqflite.firstIntValue(
          await db.rawQuery('''
            SELECT MAX(paid) FROM (
              SELECT SUM(e.amount_paisa) AS paid FROM ledger_entries e
              JOIN customers c ON c.id = e.customer_id
              WHERE e.is_deleted = 0 AND e.type = 'paymentReceived'
                AND c.is_archived = 0
              GROUP BY e.customer_id
            )
          '''),
        ) ??
        0;
  }
}
