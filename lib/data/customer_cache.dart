import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/ledger_entry.dart';
import '../models/open_credit.dart';
import '../services/ledger_calculator.dart';

// Keeps the cached numbers on each customer (balance, oldest unpaid
// udhaar, last activity, last payment, open udhaar with due dates) in
// step with their ledger.
//
// Every time an entry is added, edited or deleted, the repository calls
// `refreshCustomerCache` in the SAME database transaction, so the cache
// can never disagree with the entries.

/// Re-adds one customer's entries and saves the results on the customer.
/// `db` can be the database or an open transaction.
Future<void> refreshCustomerCache(DatabaseExecutor db, int customerId) async {
  final List<Map<String, Object?>> rows = await db.query(
    'ledger_entries',
    where: 'customer_id = ? AND is_deleted = 0',
    whereArgs: [customerId],
  );
  final LedgerSummary summary = summarizeLedger(
    rows.map(LedgerEntry.fromMap).toList(),
  );

  await db.update(
    'customers',
    {
      'balance_paisa': summary.balancePaisa,
      'oldest_unpaid_at': summary.oldestUnpaidAt?.toIso8601String(),
      'last_activity_at': summary.lastActivityAt?.toIso8601String(),
      'last_payment_at': summary.lastPaymentAt?.toIso8601String(),
      // The unpaid udhaar with their due dates, as JSON text.
      'open_credits': jsonEncode([
        for (final CreditAllocation c in summary.openCredits)
          OpenCredit(
            dueDate: c.dueDate,
            remainingPaisa: c.remainingPaisa,
          ).toJson(),
      ]),
    },
    where: 'id = ?',
    whereArgs: [customerId],
  );
}

/// Refreshes every customer. Used after the database upgrade and after
/// restoring a backup.
Future<void> refreshAllCustomerCaches(DatabaseExecutor db) async {
  final List<Map<String, Object?>> ids = await db.query(
    'customers',
    columns: ['id'],
  );
  for (final Map<String, Object?> row in ids) {
    await refreshCustomerCache(db, row['id'] as int);
  }
}
