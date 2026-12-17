import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';

/// Small tests for the Customer model. No screen is needed here,
/// so these are plain `test`s, not `testWidgets`.
void main() {
  test('initial is the first letter in capitals', () {
    const customer = Customer(id: '1', name: 'zahid Khan');
    expect(customer.initial, 'Z');
  });

  test('initial is "?" when the name is empty, instead of crashing', () {
    const customer = Customer(id: '1', name: '   ');
    expect(customer.initial, '?');
  });

  test('isSettled is true only when the balance is 0', () {
    expect(const Customer(id: '1', name: 'A').isSettled, isTrue);
    expect(const Customer(id: '2', name: 'B', balance: 50).isSettled, isFalse);
  });
}
