import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/scores.dart';
import 'package:udhaar_khata/services/credit_warning.dart';

/// Tests for the warning shown before giving more udhaar.
void main() {
  final DateTime now = DateTime(2026, 12, 19);

  Customer customer({int balance = 840000, int? limit}) => Customer(
    id: 1,
    name: 'Ali',
    createdAt: DateTime(2026, 1, 1),
    balancePaisa: balance,
    creditLimitPaisa: limit,
    oldestUnpaidAt: DateTime(2026, 10, 6),
  );

  test('no broken promise and under the limit: no warning', () {
    expect(
      creditWarningFor(
        customer(limit: 2000000),
        newAmountPaisa: 50000,
        brokenPromises: 0,
        now: now,
      ),
      isNull,
    );
  });

  test('broken promises: says how many, the due and its age', () {
    expect(
      creditWarningFor(
        customer(),
        newAmountPaisa: 50000,
        brokenPromises: 3,
        now: now,
      ),
      'Is customer ne 3 waday tode hain. Current due Rs 8,400 · 74 din purana.',
    );
    expect(
      creditWarningFor(
        customer(),
        newAmountPaisa: 50000,
        brokenPromises: 1,
        now: now,
      ),
      startsWith('Is customer ne 1 wada toda hai.'),
    );
  });

  test('going over the credit limit', () {
    final String? warning = creditWarningFor(
      customer(limit: 1000000),
      newAmountPaisa: 200000,
      brokenPromises: 0,
      now: now,
    );
    expect(warning, contains('Credit limit Rs 10,000'));
    expect(warning, contains('Rs 10,400'));
  });

  test('trust tier D or E warns too; A to C does not', () {
    expect(
      creditWarningFor(
        customer(),
        newAmountPaisa: 50000,
        brokenPromises: 0,
        now: now,
        trust: const TrustScore(score: 32, tier: TrustTier.e),
      ),
      'Trust score 32 (E · Stop credit). Current due Rs 8,400 · 74 din purana.',
    );
    expect(
      creditWarningFor(
        customer(),
        newAmountPaisa: 50000,
        brokenPromises: 0,
        now: now,
        trust: const TrustScore(score: 55, tier: TrustTier.c),
      ),
      isNull,
    );
    expect(
      creditWarningFor(
        customer(),
        newAmountPaisa: 50000,
        brokenPromises: 0,
        now: now,
        trust: const TrustScore(score: 50),
      ),
      isNull,
    );
  });
}
