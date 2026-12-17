import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';

/// Small tests for the Customer model. No screen is needed here,
/// so these are plain `test`s, not `testWidgets`.
void main() {
  // A fixed date so every test uses the same value.
  final DateTime date = DateTime(2026, 12, 17);

  test('initial is the first letter in capitals', () {
    final customer = Customer(name: 'zahid Khan', createdAt: date);
    expect(customer.initial, 'Z');
  });

  test('initial is "?" when the name is empty, instead of crashing', () {
    final customer = Customer(name: '   ', createdAt: date);
    expect(customer.initial, '?');
  });

  test('isSettled is true only when the balance is 0', () {
    expect(Customer(name: 'A', createdAt: date).isSettled, isTrue);
    expect(
      Customer(name: 'B', createdAt: date, balance: 50).isSettled,
      isFalse,
    );
  });

  test('toMap and fromMap keep the same data', () {
    final customer = Customer(
      name: 'Zahid Khan',
      phone: '0300-1234567',
      createdAt: date,
    );

    // Pretend the database saved it with id 7 and calculated a balance.
    final Map<String, Object?> row = {
      ...customer.toMap(),
      'id': 7,
      'balance': 1200,
    };
    final Customer loaded = Customer.fromMap(row);

    expect(loaded.id, 7);
    expect(loaded.name, 'Zahid Khan');
    expect(loaded.phone, '0300-1234567');
    expect(loaded.createdAt, date);
    expect(loaded.balance, 1200);
  });

  test('toMap does not save id or balance', () {
    final Map<String, Object?> row = Customer(
      name: 'A',
      createdAt: date,
      balance: 99,
    ).toMap();
    expect(row.containsKey('id'), isFalse);
    expect(row.containsKey('balance'), isFalse);
  });
}
