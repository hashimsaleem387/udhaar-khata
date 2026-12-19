import 'package:sqflite/sqflite.dart';

import '../models/activity_log_entry.dart';
import '../models/customer.dart';
import 'activity_log_repository.dart';
import 'app_database.dart';
import 'auto_reminder_repository.dart';
import 'data_changes.dart';

/// Saves, loads, archives and deletes customers.
///
/// Screens never write SQL themselves; they ask this class. Every change
/// is also written to the activity log in the same transaction.
class CustomerRepository {
  CustomerRepository(this._db);

  static final CustomerRepository instance = CustomerRepository(
    AppDatabase.instance,
  );

  final AppDatabase _db;

  /// Loads customers A to Z, with their cached balance.
  /// Archived customers are left out unless `archived` is true, in which
  /// case ONLY archived customers are loaded.
  Future<List<Customer>> getCustomers({bool archived = false}) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'customers',
      where: 'is_archived = ?',
      whereArgs: [archived ? 1 : 0],
      orderBy: 'name COLLATE NOCASE',
    );
    // Turn every database row into a Customer object.
    return rows.map(Customer.fromMap).toList();
  }

  /// Loads one customer, or null if they no longer exist.
  Future<Customer?> getCustomer(int id) async {
    final Database db = await _db.database;
    // `?` is filled with `id` by sqflite. Never paste values into SQL
    // yourself: this keeps names like O'Brien from breaking the query.
    final List<Map<String, Object?>> rows = await db.query(
      'customers',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : Customer.fromMap(rows.first);
  }

  /// Saves a new customer and returns the id the database gave it.
  Future<int> insertCustomer(Customer customer) async {
    final Database db = await _db.database;
    // A transaction = "all of these, or none of them".
    final int newId = await db.transaction((txn) async {
      final int id = await txn.insert('customers', customer.toMap());
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.customerCreate,
        customerId: id,
        newValue: customer.toMap(),
      );
      return id;
    });
    DataChanges.instance.notify();
    return newId;
  }

  /// Saves changes to an existing customer's details.
  Future<void> updateCustomer(Customer customer) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      final Map<String, Object?>? old = await _row(txn, customer.id!);
      await txn.update(
        'customers',
        customer.toMap(),
        where: 'id = ?',
        whereArgs: [customer.id],
      );
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.customerUpdate,
        customerId: customer.id,
        oldValue: old,
        newValue: customer.toMap(),
      );
      // Reminders turned off: unsent automatic ones are cancelled.
      await AutoReminderRepository.cancelUnneeded(txn, customerId: customer.id);
    });
    DataChanges.instance.notify();
  }

  /// Changes the due-date and reminder settings of many customers at
  /// once (Reminders → Due settings for many). Only the settings passed
  /// change; `() => null` clears one (back to the shop default).
  /// Each customer's change goes in the activity log.
  Future<void> updateManyDueSettings(
    List<int> ids, {
    int? Function()? defaultDueDays,
    int? Function()? fixedMonthlyDueDay,
    bool? remindersEnabled,
  }) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      for (final int id in ids) {
        final Map<String, Object?>? old = await _row(txn, id);
        if (old == null) continue;
        final Customer updated = Customer.fromMap(old).copyWith(
          defaultDueDays: defaultDueDays,
          fixedMonthlyDueDay: fixedMonthlyDueDay,
          remindersEnabled: remindersEnabled,
        );
        await txn.update(
          'customers',
          updated.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
        await ActivityLogRepository.write(
          txn,
          action: ActivityAction.customerUpdate,
          customerId: id,
          oldValue: old,
          newValue: updated.toMap(),
        );
        await AutoReminderRepository.cancelUnneeded(txn, customerId: id);
      }
    });
    DataChanges.instance.notify();
  }

  /// Hides a customer from the lists. Their khata is KEPT, and they can
  /// be brought back with `unarchiveCustomer`.
  Future<void> archiveCustomer(int id) => _setArchived(id, true);

  /// Brings an archived customer back into the lists.
  Future<void> unarchiveCustomer(int id) => _setArchived(id, false);

  Future<void> _setArchived(int id, bool archived) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      await txn.update(
        'customers',
        {'is_archived': archived ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      await ActivityLogRepository.write(
        txn,
        action: archived
            ? ActivityAction.customerArchive
            : ActivityAction.customerUnarchive,
        customerId: id,
      );
      await AutoReminderRepository.cancelUnneeded(txn, customerId: id);
    });
    DataChanges.instance.notify();
  }

  /// Deletes a customer FOREVER, with all their entries, promises and
  /// reminders (the database does that via ON DELETE CASCADE).
  /// The activity log keeps a copy of their details.
  Future<void> deleteCustomerPermanently(int id) async {
    final Database db = await _db.database;
    await db.transaction((txn) async {
      final Map<String, Object?>? old = await _row(txn, id);
      await txn.delete('customers', where: 'id = ?', whereArgs: [id]);
      await ActivityLogRepository.write(
        txn,
        action: ActivityAction.customerDelete,
        customerId: id,
        oldValue: old,
      );
    });
    DataChanges.instance.notify();
  }

  /// True if another customer already has this name.
  /// Capitals don't matter: "zahid khan" matches "Zahid Khan".
  /// When editing, pass `exceptId` so the customer doesn't match itself.
  Future<bool> nameExists(String name, {int? exceptId}) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) FROM customers '
      'WHERE name = ? COLLATE NOCASE AND id != ?',
      // -1 is never a real id, so with no exceptId nothing is skipped.
      [name, exceptId ?? -1],
    );
    return (Sqflite.firstIntValue(rows) ?? 0) > 0;
  }

  /// The customer who already uses this phone number (as their main or
  /// second number), or null. Same phone = probably the same person.
  /// `phone` must already be normalized ("+923001234567").
  Future<Customer?> findByPhone(String phone, {int? exceptId}) async {
    final Database db = await _db.database;
    final List<Map<String, Object?>> rows = await db.query(
      'customers',
      where: '(phone = ? OR alt_phone = ?) AND id != ?',
      whereArgs: [phone, phone, exceptId ?? -1],
      limit: 1,
    );
    return rows.isEmpty ? null : Customer.fromMap(rows.first);
  }

  /// The raw row of one customer (for the activity log).
  Future<Map<String, Object?>?> _row(DatabaseExecutor db, int id) async {
    final List<Map<String, Object?>> rows = await db.query(
      'customers',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first;
  }
}
