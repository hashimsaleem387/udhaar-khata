import 'package:sqflite/sqflite.dart';

import '../models/reminder.dart';
import '../models/reminder_batch.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_item.dart';
import 'app_database.dart';
import 'data_changes.dart';
import 'reminder_repository.dart';

/// Saves "bulk reminders" runs. Each run is a batch, and each person in
/// it is a reminder with status "due" until you send or skip it. A run
/// you paused can be resumed later from History.
class ReminderBatchRepository {
  ReminderBatchRepository(this._db);

  static final ReminderBatchRepository instance = ReminderBatchRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// Saves a new run with one reminder per person. Returns the batch id.
  /// `reminders` only need customer, channel, template and message.
  Future<int> createBatch({
    required String source,
    required ReminderChannel channel,
    required List<Reminder> reminders,
    DateTime? now,
  }) async {
    final Database db = await _db.database;
    final DateTime time = now ?? DateTime.now();
    final int batchId = await db.transaction((txn) async {
      final int id = await txn.insert(
        'reminder_batches',
        ReminderBatch(
          createdAt: time,
          source: source,
          channel: channel,
          totalCount: reminders.length,
        ).toMap(),
      );
      for (final Reminder r in reminders) {
        await txn.insert(
          'reminders',
          Reminder(
            customerId: r.customerId,
            scheduledAt: time,
            channel: channel,
            templateId: r.templateId,
            renderedMessage: r.renderedMessage,
            kind: ReminderKind.bulk,
            status: ReminderStatus.due,
            bulkBatchId: id,
          ).toMap(),
        );
      }
      return id;
    });
    DataChanges.instance.notify();
    return batchId;
  }

  /// One run, or null.
  Future<ReminderBatch?> getBatch(int id) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminder_batches',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : ReminderBatch.fromMap(rows.first);
  }

  /// The people in a run still waiting to be sent, in order.
  Future<List<ReminderItem>> openItems(int batchId) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminders',
      where: "bulk_batch_id = ? AND status = 'due'",
      whereArgs: [batchId],
      orderBy: 'id',
    );
    return ReminderRepository.withCustomers(
      db,
      rows.map(Reminder.fromMap).toList(),
    );
  }

  /// Recent runs, newest first.
  Future<List<ReminderBatch>> recentBatches({int limit = 50}) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminder_batches',
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(ReminderBatch.fromMap).toList();
  }
}
