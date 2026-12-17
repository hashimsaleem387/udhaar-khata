import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/date_format.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/customer_transaction.dart';

/// Tests for the transaction model, the date helpers and the
/// balance getters on Customer.
void main() {
  final DateTime date = DateTime(2026, 3, 5);

  test('udhaar adds to the balance, payment takes away', () {
    final gave = CustomerTransaction(
      customerId: 1,
      type: TransactionType.gave,
      amount: 500,
      date: date,
    );
    final got = CustomerTransaction(
      customerId: 1,
      type: TransactionType.got,
      amount: 200,
      date: date,
    );
    expect(gave.signedAmount, 500);
    expect(got.signedAmount, -200);
  });

  test('toMap and fromMap keep the same data', () {
    final entry = CustomerTransaction(
      customerId: 3,
      type: TransactionType.got,
      amount: 1200,
      date: date,
      note: 'Atta 10kg',
    );

    final Map<String, Object?> row = entry.toMap();
    // Saved as plain text in the database.
    expect(row['type'], 'got');
    expect(row['date'], '2026-03-05');

    // Pretend the database gave it id 9, then read it back.
    final loaded = CustomerTransaction.fromMap({...row, 'id': 9});
    expect(loaded.id, 9);
    expect(loaded.customerId, 3);
    expect(loaded.type, TransactionType.got);
    expect(loaded.amount, 1200);
    expect(loaded.date, date);
    expect(loaded.note, 'Atta 10kg');
  });

  test('dates are shown and saved correctly', () {
    expect(formatDate(date), '5 Mar 2026');
    expect(toDateOnlyString(date), '2026-03-05');
  });

  test('customer balance: owes, settled, advance', () {
    Customer withBalance(int b) =>
        Customer(name: 'A', createdAt: date, balance: b);

    expect(withBalance(300).owesMoney, isTrue);
    expect(withBalance(0).isSettled, isTrue);
    expect(withBalance(-100).hasAdvance, isTrue);
    expect(withBalance(-100).owesMoney, isFalse);
  });
}
