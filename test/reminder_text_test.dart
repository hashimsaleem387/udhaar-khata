import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/services/reminder_scheduler.dart';

/// Tests for the words on a reminder notification.
void main() {
  final Customer ali = Customer(
    id: 1,
    name: 'Ali',
    phone: '+923451234567',
    createdAt: DateTime(2026, 1, 1),
  );
  final PaymentPromise promise = PaymentPromise(
    id: 1,
    customerId: 1,
    amountPaisa: 120000,
    promisedAt: DateTime(2026, 12, 22, 19),
    remindCustomer: true,
    createdAt: DateTime(2026, 12, 19),
  );

  test('at the promised time: "today", with the amount when shown', () {
    final text = reminderText(
      customer: ali,
      promise: promise,
      at: DateTime(2026, 12, 22, 19),
      showAmounts: true,
    );
    expect(text.title, 'Ali promised to pay Rs 1,200 today at 7:00 PM');
    expect(text.body, contains('Send WhatsApp'));
  });

  test('the day before says "tomorrow"; hidden amounts stay hidden', () {
    final text = reminderText(
      customer: ali,
      promise: promise,
      at: DateTime(2026, 12, 21, 19),
      showAmounts: false,
    );
    expect(text.title, 'Ali promised to pay tomorrow at 7:00 PM');
    expect(text.title, isNot(contains('Rs')));
  });

  test('no phone: no talk of sending', () {
    final Customer noPhone = Customer(
      id: 2,
      name: 'Zahid',
      createdAt: DateTime(2026, 1, 1),
    );
    final text = reminderText(
      customer: noPhone,
      promise: promise,
      at: DateTime(2026, 12, 20),
      showAmounts: true,
    );
    expect(text.title, contains('on 22 Dec 2026'));
    expect(text.body, contains('Mark paid'));
  });
}
