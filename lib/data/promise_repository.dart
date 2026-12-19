import 'package:sqflite/sqflite.dart';

import '../core/utils/date_format.dart';
import '../models/activity_log_entry.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import '../services/promise_evaluator.dart';
import '../services/promise_times.dart';
import 'activity_log_repository.dart';
import 'app_database.dart';
import 'customer_cache.dart';
import 'data_changes.dart';
import 'reminder_repository.dart';
import 'settings_repository.dart';

/// Saves and reads payment promises ("Customer kab dega?").
///
/// A customer has at most ONE pending promise: a new one replaces the
/// old one. Every change is written to the activity log.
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

  /// All of one customer's promises, newest first.
  Future<List<PaymentPromise>> getForCustomer(int customerId) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'payment_promises',
      where: 'customer_id = ?',
      whereArgs: [customerId],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(PaymentPromise.fromMap).toList();
  }

  /// One promise, or null.
  Future<PaymentPromise?> getPromise(int id) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'payment_promises',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : PaymentPromise.fromMap(rows.first);
  }

  /// How many promises this customer has broken, ever.
  Future<int> countBroken(int customerId) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      "SELECT COUNT(*) FROM payment_promises WHERE customer_id = ? AND status = 'broken'",
      [customerId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Saves a promise made from the customer screen (not with udhaar).
  Future<int> addPromise(PaymentPromise promise) async {
    final Database db = await _db.database;
    final int id = await db.transaction((txn) => insertPromise(txn, promise));
    DataChanges.instance.notify();
    return id;
  }

  /// Moves a promise to a new time. The old one is kept as
  /// "rescheduled" (proof) and a new one takes its place, with
  /// rescheduleCount + 1. Moving often lowers the trust score later.
  Future<int> reschedule(PaymentPromise old, DateTime newTime) async {
    final Database db = await _db.database;
    final int newId = await db.transaction((txn) async {
      final DateTime now = DateTime.now();
      await _resolve(txn, old, PromiseStatus.rescheduled, now);
      final choices = preReminderChoicesOf(old.preReminderOffsets);
      final PaymentPromise moved = PaymentPromise(
        customerId: old.customerId,
        entryId: old.entryId,
        amountPaisa: old.amountPaisa,
        promisedAt: newTime,
        rescheduleCount: old.rescheduleCount + 1,
        remindOwner: old.remindOwner,
        remindCustomer: old.remindCustomer,
        preReminderOffsets: preReminderOffsetsFor(
          newTime,
          dayBefore: choices.dayBefore,
          morningOf: choices.morningOf,
        ),
        createdAt: old.createdAt,
      );
      final int id = await insertPromise(
        txn,
        moved,
        action: ActivityAction.promiseReschedule,
      );
      // The udhaar it came with is now due on the new day.
      final int? entryId = old.entryId;
      if (entryId != null) {
        await txn.update(
          'ledger_entries',
          {'due_date': toDateOnlyString(newTime), 'promise_id': id},
          where: 'id = ?',
          whereArgs: [entryId],
        );
        await refreshCustomerCache(txn, old.customerId);
      }
      return id;
    });
    DataChanges.instance.notify();
    return newId;
  }

  /// Cancels a pending promise and its reminders.
  Future<void> cancel(PaymentPromise promise) async {
    final Database db = await _db.database;
    await db.transaction(
      (txn) => _resolve(txn, promise, PromiseStatus.cancelled, DateTime.now()),
    );
    DataChanges.instance.notify();
  }

  /// Checks every pending promise (kept? broken?). Run when the app
  /// opens and once a day in the background.
  /// Returns the promises that just got an outcome.
  Future<List<PaymentPromise>> evaluateAll({DateTime? now}) async {
    final Database db = await _db.database;
    final List<PaymentPromise> changed = await db.transaction(
      (txn) => evaluatePending(txn, now: now ?? DateTime.now()),
    );
    if (changed.isNotEmpty) DataChanges.instance.notify();
    return changed;
  }

  // ---- Used inside transactions (also by LedgerRepository) ----

  /// Saves a new promise and plans its reminders. An older pending
  /// promise of the same customer is cancelled: the new one replaces it.
  static Future<int> insertPromise(
    DatabaseExecutor txn,
    PaymentPromise promise, {
    String action = ActivityAction.promiseCreate,
  }) async {
    final List<Map<String, Object?>> pending = await txn.query(
      'payment_promises',
      where: "customer_id = ? AND status = 'pending'",
      whereArgs: [promise.customerId],
    );
    for (final Map<String, Object?> row in pending) {
      await _resolve(
        txn,
        PaymentPromise.fromMap(row),
        PromiseStatus.cancelled,
        DateTime.now(),
      );
    }

    final int id = await txn.insert('payment_promises', promise.toMap());
    final PaymentPromise saved = PaymentPromise.fromMap({
      ...promise.toMap(),
      'id': id,
    });
    await ReminderRepository.createForPromise(txn, saved);
    await ActivityLogRepository.write(
      txn,
      action: action,
      customerId: promise.customerId,
      entryId: promise.entryId,
      newValue: saved.toMap(),
    );
    return id;
  }

  /// Checks pending promises (of one customer, or all) and saves the
  /// outcome of those that are decided. Returns them, with new status.
  static Future<List<PaymentPromise>> evaluatePending(
    DatabaseExecutor txn, {
    int? customerId,
    required DateTime now,
  }) async {
    final int graceDays = (await SettingsRepository.loadFrom(txn)).graceDays;
    final List<Map<String, Object?>> rows = await txn.query(
      'payment_promises',
      where: customerId == null
          ? "status = 'pending'"
          : "status = 'pending' AND customer_id = ?",
      whereArgs: customerId == null ? null : [customerId],
    );

    final List<PaymentPromise> changed = [];
    for (final Map<String, Object?> row in rows) {
      final PaymentPromise promise = PaymentPromise.fromMap(row);
      final List<Map<String, Object?>> payments = await txn.query(
        'ledger_entries',
        where:
            "customer_id = ? AND type = 'paymentReceived' "
            'AND is_deleted = 0 AND created_at >= ?',
        whereArgs: [promise.customerId, promise.createdAt.toIso8601String()],
      );
      final List<Map<String, Object?>> customer = await txn.query(
        'customers',
        columns: ['balance_paisa'],
        where: 'id = ?',
        whereArgs: [promise.customerId],
      );
      final PromiseOutcome outcome = evaluatePromise(
        promise,
        payments: payments.map(LedgerEntry.fromMap).toList(),
        balancePaisa: customer.isEmpty
            ? 0
            : customer.first['balance_paisa'] as int,
        now: now,
        graceDays: graceDays,
      );
      if (outcome.status == PromiseStatus.pending) continue;
      await _resolve(txn, promise, outcome.status, outcome.resolvedAt ?? now);
      changed.add(
        PaymentPromise.fromMap({
          ...promise.toMap(),
          'id': promise.id,
          'status': outcome.status.name,
          'resolved_at': (outcome.resolvedAt ?? now).toIso8601String(),
        }),
      );
    }
    return changed;
  }

  /// Gives a promise its outcome, cancels its waiting reminders, logs it.
  static Future<void> _resolve(
    DatabaseExecutor txn,
    PaymentPromise promise,
    PromiseStatus status,
    DateTime at,
  ) async {
    await txn.update(
      'payment_promises',
      {'status': status.name, 'resolved_at': at.toIso8601String()},
      where: 'id = ?',
      whereArgs: [promise.id],
    );
    await ReminderRepository.cancelForPromise(txn, promise.id!);
    await ActivityLogRepository.write(
      txn,
      action: status == PromiseStatus.cancelled
          ? ActivityAction.promiseCancel
          : ActivityAction.promiseResolve,
      customerId: promise.customerId,
      entryId: promise.entryId,
      oldValue: {'status': promise.status.name},
      newValue: {'id': promise.id, 'status': status.name},
    );
  }
}
