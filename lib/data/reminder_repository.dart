import 'package:sqflite/sqflite.dart';

import '../core/utils/date_format.dart';
import '../models/activity_log_entry.dart';
import '../models/customer.dart';
import '../models/payment_promise.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_item.dart';
import '../models/reminder_template.dart';
import '../services/promise_times.dart';
import '../services/template_renderer.dart';
import 'activity_log_repository.dart';
import 'app_database.dart';
import 'data_changes.dart';
import 'settings_repository.dart';

/// Saves and reads reminders: the planned messages for customers.
///
/// A reminder is never sent by the app. At its time YOU get a
/// notification, and tapping "Send WhatsApp"/"Send SMS" opens that app
/// with the message ready; you press Send.
class ReminderRepository {
  ReminderRepository(this._db);

  static final ReminderRepository instance = ReminderRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  // ---- Used inside other repositories' transactions ----

  /// Plans the reminders for a promise (the promised time, plus the
  /// extra ones before it). Nothing is planned if both "Remind me" and
  /// "Remind customer" are off.
  static Future<void> createForPromise(
    DatabaseExecutor txn,
    PaymentPromise promise, {
    DateTime? now,
  }) async {
    if (!promise.remindOwner && !promise.remindCustomer) return;
    final List<DateTime> times = promiseReminderTimes(
      promise.promisedAt,
      promise.preReminderOffsets,
      now ?? DateTime.now(),
    );
    if (times.isEmpty) return;

    final List<Map<String, Object?>> rows = await txn.query(
      'customers',
      where: 'id = ?',
      whereArgs: [promise.customerId],
    );
    if (rows.isEmpty) return;
    final Customer customer = Customer.fromMap(rows.first);
    final ReminderTemplate? template = await _friendlyTemplate(txn, customer);
    final settings = await SettingsRepository.loadFrom(txn);
    final String message = renderTemplate(
      template?.body ?? 'Assalam o Alaikum {name}, Rs {amount} - {shop_name}',
      reminderValues(
        name: customer.name,
        shopName: settings.shopName,
        shopPhone: settings.shopPhone,
        paymentInfo: settings.paymentInfo,
        amountPaisa: promise.amountPaisa,
        dueDate: promise.promisedAt,
      ),
    );

    for (final DateTime time in times) {
      await txn.insert(
        'reminders',
        Reminder(
          customerId: customer.id!,
          scheduledAt: time,
          channel: customer.preferredChannel,
          templateId: template?.id,
          renderedMessage: message,
          kind: ReminderKind.promise,
          promiseId: promise.id,
        ).toMap(),
      );
    }
  }

  /// Cancels a promise's reminders that haven't come yet or weren't sent.
  static Future<void> cancelForPromise(
    DatabaseExecutor txn,
    int promiseId,
  ) async {
    await txn.update(
      'reminders',
      {'status': ReminderStatus.cancelled.name},
      where: "promise_id = ? AND status IN ('scheduled', 'due')",
      whereArgs: [promiseId],
    );
  }

  /// The customer's own-language friendly template (the default one).
  static Future<ReminderTemplate?> _friendlyTemplate(
    DatabaseExecutor txn,
    Customer customer,
  ) async {
    final List<Map<String, Object?>> rows = await txn.query(
      'reminder_templates',
      where: 'language = ? AND tone = ?',
      whereArgs: [customer.messageLanguage.name, TemplateTone.friendly.name],
      orderBy: 'is_default DESC, id',
      limit: 1,
    );
    return rows.isEmpty ? null : ReminderTemplate.fromMap(rows.first);
  }

  // ---- Used by screens and the notification scheduler ----

  /// One reminder, or null if it doesn't exist any more.
  Future<Reminder?> getReminder(int id) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminders',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : Reminder.fromMap(rows.first);
  }

  /// Reminders still waiting for a time after `now`, earliest first.
  Future<List<Reminder>> upcoming(DateTime now) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminders',
      where: "status = 'scheduled' AND scheduled_at > ?",
      whereArgs: [now.toIso8601String()],
      orderBy: 'scheduled_at',
    );
    return rows.map(Reminder.fromMap).toList();
  }

  /// Scheduled reminders whose time has passed become "due" (waiting for
  /// you to press Send). Returns how many changed.
  Future<int> markPastAsDue(DateTime now) async {
    final Database db = await _db.database;
    return db.update(
      'reminders',
      {'status': ReminderStatus.due.name},
      where: "status = 'scheduled' AND scheduled_at <= ?",
      whereArgs: [now.toIso8601String()],
    );
  }

  /// Notes that you opened WhatsApp/SMS with this reminder (proof).
  Future<void> markSent(Reminder reminder, ReminderChannel channel) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      await txn.update(
        'reminders',
        {
          'status': ReminderStatus.sent.name,
          'channel': channel.name,
          'sent_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [reminder.id],
      );
      await _logSent(txn, reminder.id!, reminder, channel);
      await refreshBatch(txn, reminder.bulkBatchId);
    });
    DataChanges.instance.notify();
  }

  /// "Skip": this reminder won't be sent.
  Future<void> markSkipped(Reminder reminder) =>
      _setStatus(reminder, ReminderStatus.skipped);

  /// WhatsApp/SMS could not be opened.
  Future<void> markFailed(Reminder reminder) =>
      _setStatus(reminder, ReminderStatus.failed);

  /// Cancels a planned reminder (e.g. a single one you scheduled).
  Future<void> cancelReminder(Reminder reminder) =>
      _setStatus(reminder, ReminderStatus.cancelled);

  Future<void> _setStatus(Reminder reminder, ReminderStatus status) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      await txn.update(
        'reminders',
        {'status': status.name},
        where: 'id = ?',
        whereArgs: [reminder.id],
      );
      await refreshBatch(txn, reminder.bulkBatchId);
    });
    DataChanges.instance.notify();
  }

  /// Saves a single reminder you wrote: planned for later (status
  /// scheduled), or already sent just now (status sent). Returns its id.
  Future<int> addManual(Reminder reminder) async {
    final Database db = await _db.database;
    final int id = await db.transaction((txn) async {
      final int id = await txn.insert('reminders', reminder.toMap());
      if (reminder.status == ReminderStatus.sent) {
        await _logSent(txn, id, reminder, reminder.channel);
      }
      return id;
    });
    DataChanges.instance.notify();
    return id;
  }

  static Future<void> _logSent(
    DatabaseExecutor txn,
    int reminderId,
    Reminder reminder,
    ReminderChannel channel,
  ) {
    return ActivityLogRepository.write(
      txn,
      action: ActivityAction.reminderSent,
      customerId: reminder.customerId,
      newValue: {
        'reminder_id': reminderId,
        'channel': channel.name,
        'message': reminder.renderedMessage,
      },
    );
  }

  /// After a bulk reminder is sent or skipped: count the batch again and
  /// mark it finished when nothing is left to send.
  static Future<void> refreshBatch(DatabaseExecutor txn, int? batchId) async {
    if (batchId == null) return;
    final List<Map<String, Object?>> rows = await txn.rawQuery(
      "SELECT SUM(status = 'sent') AS sent, SUM(status = 'due') AS open "
      'FROM reminders WHERE bulk_batch_id = ?',
      [batchId],
    );
    final int sent = (rows.first['sent'] as int?) ?? 0;
    final int open = (rows.first['open'] as int?) ?? 0;
    await txn.update(
      'reminder_batches',
      {'sent_count': sent, 'is_finished': open == 0 ? 1 : 0},
      where: 'id = ?',
      whereArgs: [batchId],
    );
  }

  // ---- Lists for the Reminders Center ----

  /// "Due today": reminders waiting for you to press Send. That is every
  /// reminder whose time has passed, plus today's automatic ones.
  /// Left out: bulk reminders (they are sent from their own batch), and
  /// promise reminders that were only for you ("Remind customer" off).
  Future<List<ReminderItem>> dueQueue(DateTime now) async {
    final Database db = await _db.database;
    final DateTime endOfToday = dateOnly(now).add(const Duration(days: 1));
    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT * FROM reminders
      WHERE kind != 'bulk'
        AND (promise_id IS NULL OR promise_id IN
              (SELECT id FROM payment_promises WHERE remind_customer = 1))
        AND (status = 'due'
             OR (status = 'scheduled' AND scheduled_at < ?
                 AND (kind IN ('dueDate', 'overdue') OR scheduled_at <= ?)))
      ORDER BY scheduled_at, id
      ''',
      [endOfToday.toIso8601String(), now.toIso8601String()],
    );
    return withCustomers(db, rows.map(Reminder.fromMap).toList());
  }

  /// Reminder history, newest first: every customer, or just one.
  Future<List<ReminderItem>> history({int? customerId, int limit = 200}) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'reminders',
      where: customerId == null ? null : 'customer_id = ?',
      whereArgs: customerId == null ? null : [customerId],
      orderBy: 'COALESCE(sent_at, scheduled_at) DESC, id DESC',
      limit: limit,
    );
    return withCustomers(db, rows.map(Reminder.fromMap).toList());
  }

  /// When this customer was last sent a reminder, or null if never.
  Future<DateTime?> lastSentFor(int customerId) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      "SELECT MAX(sent_at) AS last FROM reminders "
      "WHERE customer_id = ? AND status = 'sent'",
      [customerId],
    );
    return parseDateOrNull(rows.first['last']);
  }

  /// When each customer was last sent a reminder (customer id -> time).
  /// Shown as "reminded 2 days ago", so nobody gets too many.
  Future<Map<int, DateTime>> lastSentTimes() async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      "SELECT customer_id, MAX(sent_at) AS last FROM reminders "
      "WHERE status = 'sent' AND sent_at IS NOT NULL GROUP BY customer_id",
    );
    return {
      for (final row in rows)
        row['customer_id'] as int: DateTime.parse(row['last'] as String),
    };
  }

  /// Adds each reminder's customer. Reminders whose customer no longer
  /// exists are left out.
  static Future<List<ReminderItem>> withCustomers(
    DatabaseExecutor db,
    List<Reminder> reminders,
  ) async {
    if (reminders.isEmpty) return const [];
    final Set<int> ids = {for (final r in reminders) r.customerId};
    final List<Map<String, Object?>> rows = await db.query(
      'customers',
      // One "?" per id: (?, ?, ?)
      where: 'id IN (${List.filled(ids.length, '?').join(', ')})',
      whereArgs: ids.toList(),
    );
    final Map<int, Customer> byId = {
      for (final row in rows) row['id'] as int: Customer.fromMap(row),
    };
    return [
      for (final Reminder r in reminders)
        if (byId[r.customerId] case final Customer c) ReminderItem(r, c),
    ];
  }

  /// "Snooze 1 day": the same reminder comes back later.
  Future<void> snooze(Reminder reminder, Duration by, {DateTime? now}) async {
    final Database db = await _db.database;
    await db.update(
      'reminders',
      {
        'status': ReminderStatus.scheduled.name,
        'scheduled_at': (now ?? DateTime.now()).add(by).toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [reminder.id],
    );
    DataChanges.instance.notify();
  }
}
