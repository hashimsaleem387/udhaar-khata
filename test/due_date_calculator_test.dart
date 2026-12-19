import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/services/due_date_calculator.dart';

/// Tests for "when should this udhaar be paid back?".
void main() {
  // Udhaar given on 5 March 2026 at 4 PM.
  final DateTime given = DateTime(2026, 3, 5, 16);

  test('1. a promise date wins over everything', () {
    expect(
      dueDateFor(
        creditDate: given,
        promiseDate: DateTime(2026, 3, 8, 18, 30),
        fixedMonthlyDueDay: 10,
        customerDueDays: 15,
        globalDueDays: 7,
      ),
      DateTime(2026, 3, 8), // the time is dropped
    );
  });

  test('2. then the fixed monthly day (salary day)', () {
    expect(
      dueDateFor(
        creditDate: given,
        fixedMonthlyDueDay: 10,
        customerDueDays: 15,
        globalDueDays: 7,
      ),
      DateTime(2026, 3, 10),
    );
  });

  test('3. then the customer\'s own days', () {
    expect(
      dueDateFor(creditDate: given, customerDueDays: 15, globalDueDays: 7),
      DateTime(2026, 3, 20),
    );
  });

  test('4. then the shop default, crossing into the next month', () {
    expect(
      dueDateFor(creditDate: DateTime(2026, 3, 28), globalDueDays: 7),
      DateTime(2026, 4, 4),
    );
  });

  test('monthly day: strictly after the udhaar day', () {
    expect(nextMonthlyDay(DateTime(2026, 3, 5), 10), DateTime(2026, 3, 10));
    expect(nextMonthlyDay(DateTime(2026, 3, 10, 9), 10), DateTime(2026, 4, 10));
    expect(nextMonthlyDay(DateTime(2026, 3, 25), 10), DateTime(2026, 4, 10));
    // December rolls over into January of the next year.
    expect(nextMonthlyDay(DateTime(2026, 12, 20), 5), DateTime(2027, 1, 5));
  });

  test('monthly day 31 uses the last day of short months', () {
    expect(nextMonthlyDay(DateTime(2026, 2, 3), 31), DateTime(2026, 2, 28));
    expect(nextMonthlyDay(DateTime(2028, 2, 3), 31), DateTime(2028, 2, 29));
    expect(nextMonthlyDay(DateTime(2026, 4, 30), 31), DateTime(2026, 5, 31));
  });
}
