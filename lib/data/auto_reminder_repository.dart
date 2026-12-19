import 'package:sqflite/sqflite.dart';

import '../core/utils/date_format.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/reminder.dart';
import '../models/reminder_template.dart';
import '../services/reminder_messages.dart';
import '../services/reminder_rules.dart';
import 'app_database.dart';
import 'data_changes.dart';
import 'settings_repository.dart';

/// Plans the automatic reminders (before due, due date, overdue) into the
/// "Due today" list. Runs when the app opens, when you come back to it,
/// and once a day in the background. Running it twice on the same day
/// changes nothing (each rule has a unique key per customer).
///
/// Rules it follows:
/// - each customer's opt-out, archive, and "owes nothing"
/// - at most `maxRemindersPerCustomerPerWeek` reminders in 7 days
/// - quiet hours (the reminder time is moved out of them)
/// - a newer automatic reminder replaces an older one you didn't send
/// - once dues are cleared, unsent automatic reminders are cancelled
class AutoReminderRepository {
  AutoReminderRepository(this._db);

  static final AutoReminderRepository instance = AutoReminderRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// The automatic kinds, written for SQL.
  static const String _autoKinds = "('dueDate', 'overdue')";
  static const String _openStatus = "('scheduled', 'due')";

  /// Plans today's automatic reminders. Returns how many were added.
  Future<int> planToday({DateTime? now}) async {
    final Database db = await _db.database;
    final DateTime time = now ?? DateTime.now();
    final int added = await db.transaction((txn) => _plan(txn, time));
    if (added > 0) DataChanges.instance.notify();
    return added;
  }

  Future<int> _plan(Transaction txn, DateTime now) async {
    final AppSettings settings = await SettingsRepository.loadFrom(txn);
    await cancelUnneeded(txn, rulesOn: settings.autoRemindersEnabled);
    if (!settings.autoRemindersEnabled) return 0;

    final List<Customer> customers = (await txn.query(
      'customers',
      where:
          'is_archived = 0 AND balance_paisa > 0 AND reminders_enabled = 1 '
          'AND phone IS NOT NULL',
    )).map(Customer.fromMap).toList();
    final Set<int> withPromise = {
      for (final row in await txn.rawQuery(
        "SELECT DISTINCT customer_id FROM payment_promises "
        "WHERE status = 'pending'",
      ))
        row['customer_id'] as int,
    };
    final List<ReminderTemplate> templates = (await txn.query(
      'reminder_templates',
      orderBy: 'id',
    )).map(ReminderTemplate.fromMap).toList();

    final DateTime day = dateOnly(now);
    final DateTime weekAgo = now.subtract(const Duration(days: 7));
    int added = 0;
    for (final Customer customer in customers) {
      final RuleHit? hit = ruleFor(
        customer: customer,
        day: day,
        settings: settings,
        hasPendingPromise: withPromise.contains(customer.id),
      );
      if (hit == null) continue;
      if (await _alreadyPlanned(txn, customer.id!, hit.key)) continue;

      // An older automatic reminder you didn't send is replaced by this
      // newer one (so the list has one line per customer).
      await txn.update(
        'reminders',
        {'status': ReminderStatus.cancelled.name},
        where:
            'customer_id = ? AND kind IN $_autoKinds '
            'AND status IN $_openStatus',
        whereArgs: [customer.id],
      );
      final int max = settings.maxRemindersPerCustomerPerWeek;
      if (max > 0 && await _countSince(txn, customer.id!, weekAgo) >= max) {
        continue;
      }

      final ReminderTemplate? template = pickTemplate(
        templates,
        customer.messageLanguage,
        hit.tone,
      );
      await txn.insert(
        'reminders',
        Reminder(
          customerId: customer.id!,
          scheduledAt: autoReminderTime(day, settings),
          channel: customer.preferredChannel,
          templateId: template?.id,
          renderedMessage: customerMessage(
            customer,
            settings,
            template,
            day,
            dueDate: hit.dueDate,
          ),
          kind: hit.kind,
          ruleKey: hit.key,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      added++;
    }
    return added;
  }

  /// Cancels automatic reminders not sent yet for customers who owe
  /// nothing now, turned reminders off, or were archived. With the rules
  /// switched off (`rulesOn` false), cancels every unsent automatic one.
  static Future<void> cancelUnneeded(
    DatabaseExecutor txn, {
    bool rulesOn = true,
    int? customerId,
  }) async {
    final String who = rulesOn
        ? 'AND customer_id IN (SELECT id FROM customers WHERE '
              'balance_paisa <= 0 OR reminders_enabled = 0 OR is_archived = 1)'
        : '';
    await txn.rawUpdate(
      "UPDATE reminders SET status = 'cancelled' "
      'WHERE kind IN $_autoKinds AND status IN $_openStatus '
      '${customerId == null ? '' : 'AND customer_id = ?'} $who',
      [?customerId],
    );
  }

  static Future<bool> _alreadyPlanned(
    DatabaseExecutor txn,
    int customerId,
    String key,
  ) async {
    final List<Map<String, Object?>> rows = await txn.query(
      'reminders',
      columns: ['id'],
      where: 'customer_id = ? AND rule_key = ?',
      whereArgs: [customerId, key],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Reminders sent or still planned for this customer since `since`.
  static Future<int> _countSince(
    DatabaseExecutor txn,
    int customerId,
    DateTime since,
  ) async {
    final List<Map<String, Object?>> rows = await txn.rawQuery(
      'SELECT COUNT(*) FROM reminders WHERE customer_id = ? '
      "AND status IN ('scheduled', 'due', 'sent') "
      'AND COALESCE(sent_at, scheduled_at) >= ?',
      [customerId, since.toIso8601String()],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// For the daily digest: how many customers the rules will remind on
  /// `day`, and what they owe. Plans nothing.
  Future<({int count, int totalPaisa})> previewFor(DateTime day) async {
    final Database db = await _db.database;
    final AppSettings settings = await SettingsRepository.loadFrom(db);
    final List<Customer> customers = (await db.query(
      'customers',
      where: 'is_archived = 0 AND balance_paisa > 0',
    )).map(Customer.fromMap).toList();
    final Set<int> withPromise = {
      for (final row in await db.rawQuery(
        "SELECT DISTINCT customer_id FROM payment_promises "
        "WHERE status = 'pending'",
      ))
        row['customer_id'] as int,
    };
    int count = 0, total = 0;
    for (final Customer c in customers) {
      final RuleHit? hit = ruleFor(
        customer: c,
        day: dateOnly(day),
        settings: settings,
        hasPendingPromise: withPromise.contains(c.id),
      );
      if (hit == null) continue;
      count++;
      total += c.balancePaisa;
    }
    return (count: count, totalPaisa: total);
  }
}
