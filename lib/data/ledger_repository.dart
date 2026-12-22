import 'package:sqflite/sqflite.dart';

import '../core/utils/date_format.dart';
import '../models/activity_log_entry.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/entry_item.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import '../services/due_date_calculator.dart';
import '../services/item_suggestions.dart';
import 'activity_log_repository.dart';
import 'app_database.dart';
import 'auto_reminder_repository.dart';
import 'customer_cache.dart';
import 'data_changes.dart';
import 'promise_repository.dart';
import 'settings_repository.dart';

/// Saves and loads ledger entries (udhaar, payments, write-offs,
/// adjustments).
///
/// Each change does three things in ONE transaction:
///   1. change the entry,
///   2. write it in the activity log (proof),
///   3. refresh the customer's cached balance.
/// So the balance and the log can never get out of step with the entries.
class LedgerRepository {
  LedgerRepository(this._db);

  static final LedgerRepository instance = LedgerRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// One customer's entries, newest first. Deleted entries are left out
  /// unless `includeDeleted` is true.
  Future<List<LedgerEntry>> getEntries(
    int customerId, {
    bool includeDeleted = false,
  }) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'ledger_entries',
      where: includeDeleted
          ? 'customer_id = ?'
          : 'customer_id = ? AND is_deleted = 0',
      whereArgs: [customerId],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  /// Every item text written before ("Ghee 2kg"), most used first, for
  /// the autocomplete in the udhaar form. Only the newest 2,000
  /// itemized entries are read, so it stays quick in a big khata.
  Future<List<String>> pastItemTexts() async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'ledger_entries',
      columns: ['items'],
      where: "items IS NOT NULL AND items != '' AND is_deleted = 0",
      orderBy: 'created_at DESC, id DESC',
      limit: 2000,
    );
    return rankItemTexts(rows.map((r) => EntryItem.decodeList(r['items'])));
  }

  /// Saves a new entry and returns its id.
  ///
  /// Udhaar without a due date gets one automatically from the
  /// customer's due-date settings or the shop's default.
  ///
  /// Udhaar can come with a `promise` ("Customer kab dega?"): then the
  /// promised day becomes its due date, and both are saved together.
  /// A payment checks the customer's pending promise (kept?).
  Future<int> addEntry(LedgerEntry entry, {PaymentPromise? promise}) async {
    final Database db = await _db.database;
    final int newId = await db.transaction((txn) async {
      LedgerEntry toSave = entry;
      if (promise != null) {
        toSave = entry.copyWith(dueDate: () => dateOnly(promise.promisedAt));
      } else if (entry.type == EntryType.creditGiven && entry.dueDate == null) {
        final DateTime due = await _defaultDueDate(txn, entry);
        toSave = entry.copyWith(dueDate: () => due);
      }

      final int id = await txn.insert('ledger_entries', toSave.toMap());
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.entryCreate,
        customerId: entry.customerId,
        entryId: id,
        newValue: toSave.toMap(),
      );
      if (promise != null) {
        final int promiseId = await PromiseRepository.insertPromise(
          txn,
          promise.withEntryId(id),
        );
        await txn.update(
          'ledger_entries',
          {'promise_id': promiseId},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      await refreshCustomerCache(txn, entry.customerId);
      await _checkPromises(txn, entry.customerId);
      return id;
    });
    DataChanges.instance.notify();
    return newId;
  }

  /// Saves changes to an entry. A reason is required, and the old and
  /// new versions both go in the activity log.
  ///
  /// Udhaar whose due date was cleared (e.g. because its day changed)
  /// gets a new one, worked out the same way as for a new entry.
  Future<void> editEntry(LedgerEntry updated, {required String reason}) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      final Map<String, Object?>? old = await _row(txn, updated.id!);
      DateTime? due = updated.dueDate;
      if (updated.type == EntryType.creditGiven && due == null) {
        due = await _defaultDueDate(txn, updated);
      }
      final LedgerEntry toSave = updated.copyWith(
        dueDate: () => due,
        editedAt: () => DateTime.now(),
        editReason: () => reason,
      );
      await txn.update(
        'ledger_entries',
        toSave.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.entryEdit,
        customerId: updated.customerId,
        entryId: updated.id,
        oldValue: old,
        newValue: {...toSave.toMap(), 'reason': reason},
      );
      await refreshCustomerCache(txn, updated.customerId);
      await _checkPromises(txn, updated.customerId);
    });
    DataChanges.instance.notify();
  }

  /// "Deletes" an entry by hiding it (soft delete). It can be brought
  /// back with `restoreEntry`, and the log keeps a copy.
  Future<void> deleteEntry(LedgerEntry entry, {String? reason}) =>
      _setDeleted(entry, true, reason);

  /// Brings back a deleted entry (the "Undo" button).
  Future<void> restoreEntry(LedgerEntry entry) =>
      _setDeleted(entry, false, null);

  Future<void> _setDeleted(
    LedgerEntry entry,
    bool deleted,
    String? reason,
  ) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      await txn.update(
        'ledger_entries',
        {'is_deleted': deleted ? 1 : 0},
        where: 'id = ?',
        whereArgs: [entry.id],
      );
      await ActivityLogRepository.write(
        txn,
        action: deleted
            ? ActivityAction.entryDelete
            : ActivityAction.entryRestore,
        customerId: entry.customerId,
        entryId: entry.id,
        oldValue: entry.toMap(),
        newValue: reason == null ? null : {'reason': reason},
      );
      await refreshCustomerCache(txn, entry.customerId);
      await _checkPromises(txn, entry.customerId);
    });
    DataChanges.instance.notify();
  }

  /// A payment may have kept a promise: check this customer's pending one.
  /// If they owe nothing now, their unsent automatic reminders are
  /// cancelled.
  Future<void> _checkPromises(DatabaseExecutor txn, int customerId) async {
    await PromiseRepository.evaluatePending(
      txn,
      customerId: customerId,
      now: DateTime.now(),
    );
    await AutoReminderRepository.cancelUnneeded(txn, customerId: customerId);
  }

  /// The due date for new udhaar when none was given.

  Future<DateTime> _defaultDueDate(
    DatabaseExecutor txn,
    LedgerEntry entry,
  ) async {
    final AppSettings settings = await SettingsRepository.loadFrom(txn);
    final List<Map<String, Object?>> rows = await txn.query(
      'customers',
      where: 'id = ?',
      whereArgs: [entry.customerId],
    );
    final Customer? customer = rows.isEmpty
        ? null
        : Customer.fromMap(rows.first);
    return dueDateFor(
      creditDate: entry.createdAt,
      fixedMonthlyDueDay: customer?.fixedMonthlyDueDay,
      customerDueDays: customer?.defaultDueDays,
      globalDueDays: settings.globalDefaultDueDays,
    );
  }

  Future<Map<String, Object?>?> _row(DatabaseExecutor db, int id) async {
    final List<Map<String, Object?>> rows = await db.query(
      'ledger_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first;
  }
}
