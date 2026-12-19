import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/activity_log_entry.dart';
import 'app_database.dart';

/// Writes and reads the append-only activity log.
///
/// There is deliberately NO update or delete method here: once a line is
/// in the log, it stays, so it can serve as proof.
class ActivityLogRepository {
  ActivityLogRepository(this._db);

  static final ActivityLogRepository instance = ActivityLogRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// Adds one line to the log. `db` can be an open transaction, so the
  /// log line is saved together with the change it describes (or not at
  /// all if that change fails).
  ///
  /// `oldValue` / `newValue` are usually rows (Maps); they are saved as
  /// JSON text.
  static Future<void> write(
    DatabaseExecutor db, {
    required String action,
    int? customerId,
    int? entryId,
    Object? oldValue,
    Object? newValue,
  }) async {
    await db.insert(
      'activity_log',
      ActivityLogEntry(
        timestamp: DateTime.now(),
        action: action,
        customerId: customerId,
        entryId: entryId,
        oldValue: oldValue == null ? null : jsonEncode(oldValue),
        newValue: newValue == null ? null : jsonEncode(newValue),
      ).toMap(),
    );
  }

  /// One customer's log, newest first.
  Future<List<ActivityLogEntry>> getForCustomer(int customerId) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'activity_log',
      where: 'customer_id = ?',
      whereArgs: [customerId],
      orderBy: 'timestamp DESC, id DESC',
    );
    return rows.map(ActivityLogEntry.fromMap).toList();
  }
}
