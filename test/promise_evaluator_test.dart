import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/services/promise_evaluator.dart';

/// Tests for "was the promise kept or broken?".
/// The promise: Rs 1,000 (100000 paisa) by 20 Dec 2026, 10 AM,
/// made on 15 Dec. With 1 grace day the deadline is 21 Dec, 10 AM.
void main() {
  final PaymentPromise promise = PaymentPromise(
    id: 1,
    customerId: 1,
    amountPaisa: 100000,
    promisedAt: DateTime(2026, 12, 20, 10),
    createdAt: DateTime(2026, 12, 15, 9),
  );

  LedgerEntry pay(int paisa, DateTime when, {bool deleted = false}) =>
      LedgerEntry(
        customerId: 1,
        type: EntryType.paymentReceived,
        amountPaisa: paisa,
        createdAt: when,
        isDeleted: deleted,
      );

  PromiseOutcome check(
    List<LedgerEntry> payments, {
    required DateTime now,
    int balance = 100000,
  }) => evaluatePromise(
    promise,
    payments: payments,
    balancePaisa: balance,
    now: now,
    graceDays: 1,
  );

  test('the deadline is the promised time plus grace days', () {
    expect(promiseDeadline(promise, 1), DateTime(2026, 12, 21, 10));
    expect(promiseDeadline(promise, 0), promise.promisedAt);
  });

  test('nothing paid, deadline not passed: still pending', () {
    expect(
      check([], now: DateTime(2026, 12, 20, 18)).status,
      PromiseStatus.pending,
    );
  });

  test('nothing paid after the deadline: broken', () {
    final outcome = check([], now: DateTime(2026, 12, 22));
    expect(outcome.status, PromiseStatus.broken);
    expect(outcome.resolvedAt, DateTime(2026, 12, 21, 10));
  });

  test('full amount paid (even in two parts): kept, at the last payment', () {
    final outcome = check([
      pay(40000, DateTime(2026, 12, 18)),
      pay(60000, DateTime(2026, 12, 19)),
    ], now: DateTime(2026, 12, 19, 12));
    expect(outcome.status, PromiseStatus.kept);
    expect(outcome.resolvedAt, DateTime(2026, 12, 19));
  });

  test('paid in the grace period still counts as kept', () {
    expect(
      check([
        pay(100000, DateTime(2026, 12, 21, 9)),
      ], now: DateTime(2026, 12, 22)).status,
      PromiseStatus.kept,
    );
  });

  test('some paid by the deadline: partly kept', () {
    expect(
      check([
        pay(30000, DateTime(2026, 12, 20)),
      ], now: DateTime(2026, 12, 22)).status,
      PromiseStatus.partiallyKept,
    );
  });

  test('some paid, deadline not passed: still pending', () {
    expect(
      check([
        pay(30000, DateTime(2026, 12, 20)),
      ], now: DateTime(2026, 12, 20, 12)).status,
      PromiseStatus.pending,
    );
  });

  test('paid less, but the whole balance is cleared: kept', () {
    expect(
      check(
        [pay(70000, DateTime(2026, 12, 19))],
        now: DateTime(2026, 12, 19, 12),
        balance: 0,
      ).status,
      PromiseStatus.kept,
    );
  });

  test('payments before the promise, after the deadline or deleted '
      'do not count', () {
    expect(
      check([
        pay(100000, DateTime(2026, 12, 14)), // before the promise
        pay(100000, DateTime(2026, 12, 23)), // too late
        pay(100000, DateTime(2026, 12, 19), deleted: true),
      ], now: DateTime(2026, 12, 24)).status,
      PromiseStatus.broken,
    );
  });

  test('udhaar given is not a payment', () {
    expect(
      check([
        LedgerEntry(
          customerId: 1,
          type: EntryType.creditGiven,
          amountPaisa: 100000,
          createdAt: DateTime(2026, 12, 19),
        ),
      ], now: DateTime(2026, 12, 24)).status,
      PromiseStatus.broken,
    );
  });
}
