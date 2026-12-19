import 'package:sqflite/sqflite.dart';

import '../core/utils/date_format.dart';
import '../models/payment_promise.dart';
import 'app_database.dart';

/// Reads payment promises ("Customer kab dega?").
///
/// For now only what the home screen needs. Making, keeping and breaking
/// promises comes with the "Promise to pay" feature.
class PromiseRepository {
  PromiseRepository(this._db);

  static final PromiseRepository instance = PromiseRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// How many pending promises fall on `day` (any time that day).
  Future<int> countPendingOn(DateTime day) async {
    final Database db = await _db.database;
    final DateTime start = dateOnly(day);
    final DateTime end = start.add(const Duration(days: 1));
    // Dates are saved as ISO text ("2026-12-19T15:00:00.000"), and ISO
    // text sorts in time order, so `>=` and `<` compare times correctly.
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) FROM payment_promises '
      "WHERE status = 'pending' AND promised_at >= ? AND promised_at < ?",
      [start.toIso8601String(), end.toIso8601String()],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// The ids of customers with a pending promise on `day`.
  Future<Set<int>> customerIdsWithPendingOn(DateTime day) async {
    final Database db = await _db.database;
    final DateTime start = dateOnly(day);
    final DateTime end = start.add(const Duration(days: 1));
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT DISTINCT customer_id FROM payment_promises '
      "WHERE status = 'pending' AND promised_at >= ? AND promised_at < ?",
      [start.toIso8601String(), end.toIso8601String()],
    );
    return {for (final row in rows) row['customer_id'] as int};
  }

  /// One customer's next pending promise (the soonest), or null.
  Future<PaymentPromise?> nextPendingFor(int customerId) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'payment_promises',
      where: "customer_id = ? AND status = 'pending'",
      whereArgs: [customerId],
      orderBy: 'promised_at',
      limit: 1,
    );
    return rows.isEmpty ? null : PaymentPromise.fromMap(rows.first);
  }

  /// The ids of customers whose LATEST promise was broken.
  /// (A broken promise followed by a kept one no longer counts.)
  Future<Set<int>> customerIdsWithBrokenPromise() async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT p.customer_id
      FROM payment_promises p
      WHERE p.status = 'broken'
        AND p.promised_at = (
          SELECT MAX(q.promised_at) FROM payment_promises q
          WHERE q.customer_id = p.customer_id
            AND q.status NOT IN ('cancelled', 'rescheduled'))
    ''');
    return {for (final row in rows) row['customer_id'] as int};
  }
}
