import 'package:sqflite/sqflite.dart';

import '../models/activity_log_entry.dart';
import '../models/customer.dart';
import '../models/payment_promise.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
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
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.reminderSent,
        customerId: reminder.customerId,
        newValue: {
          'reminder_id': reminder.id,
          'channel': channel.name,
          'message': reminder.renderedMessage,
        },
      );
    });
    DataChanges.instance.notify();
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
