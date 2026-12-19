import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/customer_search.dart';
import 'package:udhaar_khata/models/customer.dart';

/// Tests for searching and sorting the home list.
void main() {
  final DateTime date = DateTime(2026, 12, 17);

  // A small shop: some owe money, one is settled, one has an advance.
  final List<Customer> customers = [
    Customer(id: 1, name: 'Zahid Khan', createdAt: date, balancePaisa: 500),
    Customer(id: 2, name: 'ali Raza', createdAt: date, balancePaisa: 12400),
    Customer(id: 3, name: 'Mehr Bibi', createdAt: date, balancePaisa: 0),
    Customer(id: 4, name: 'Usman Shah', createdAt: date, balancePaisa: -200),
    Customer(id: 5, name: 'Bilal Khan', createdAt: date, balancePaisa: 500),
  ];

  /// Just the names, to make the checks short.
  List<String> names(List<Customer> list) => list.map((c) => c.name).toList();

  test('highest balance first; same balance goes A to Z', () {
    final result = searchAndSortCustomers(customers);
    expect(names(result), [
      'ali Raza', // 12400
      'Bilal Khan', // 500 (B before Z)
      'Zahid Khan', // 500
      'Mehr Bibi', // 0
      'Usman Shah', // -200 advance goes last
    ]);
  });

  test('name A to Z ignores capitals', () {
    final result = searchAndSortCustomers(customers, sort: CustomerSort.nameAZ);
    expect(names(result), [
      'ali Raza',
      'Bilal Khan',
      'Mehr Bibi',
      'Usman Shah',
      'Zahid Khan',
    ]);
  });

  test('search ignores capitals and extra spaces, matches part of a name', () {
    final result = searchAndSortCustomers(customers, query: '  KHAN ');
    expect(names(result), ['Bilal Khan', 'Zahid Khan']);
  });

  test('empty search keeps everyone, no match gives an empty list', () {
    expect(searchAndSortCustomers(customers, query: '').length, 5);
    expect(searchAndSortCustomers(customers, query: 'xyz'), isEmpty);
  });

  test('the original list is not changed', () {
    searchAndSortCustomers(customers, sort: CustomerSort.nameAZ);
    expect(customers.first.name, 'Zahid Khan');
  });
}
