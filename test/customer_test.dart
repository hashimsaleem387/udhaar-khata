import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/message_language.dart';
import 'package:udhaar_khata/models/reminder_channel.dart';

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

  test('owes, settled, advance and over-limit', () {
    Customer withBalance(int paisa, {int? limit}) => Customer(
      name: 'A',
      createdAt: date,
      balancePaisa: paisa,
      creditLimitPaisa: limit,
    );

    expect(withBalance(0).isSettled, isTrue);
    expect(withBalance(30000).owesMoney, isTrue);
    expect(withBalance(-10000).hasAdvance, isTrue);
    expect(withBalance(-10000).owesMoney, isFalse);
    expect(withBalance(60000, limit: 50000).isOverLimit, isTrue);
    expect(withBalance(50000, limit: 50000).isOverLimit, isFalse);
    expect(withBalance(60000).isOverLimit, isFalse); // no limit set
  });

  test('toMap and fromMap keep all the details', () {
    final customer = Customer(
      name: 'Zahid Khan',
      phone: '+923001234567',
      altPhone: '+923451234567',
      address: 'Main Bazar',
      createdAt: date,
      creditLimitPaisa: 500000,
      defaultDueDays: 15,
      fixedMonthlyDueDay: 10,
      remindersEnabled: false,
      preferredChannel: ReminderChannel.sms,
      messageLanguage: MessageLanguage.urdu,
      tags: ['salaried', 'neighbour'],
    );

    // Pretend the database saved it with id 7 and cached a balance.
    final Customer loaded = Customer.fromMap({
      ...customer.toMap(),
      'id': 7,
      'balance_paisa': 120000,
      'last_payment_at': '2026-12-01T10:00:00.000',
    });

    expect(loaded.id, 7);
    expect(loaded.name, 'Zahid Khan');
    expect(loaded.phone, '+923001234567');
    expect(loaded.altPhone, '+923451234567');
    expect(loaded.address, 'Main Bazar');
    expect(loaded.createdAt, date);
    expect(loaded.creditLimitPaisa, 500000);
    expect(loaded.defaultDueDays, 15);
    expect(loaded.fixedMonthlyDueDay, 10);
    expect(loaded.remindersEnabled, isFalse);
    expect(loaded.preferredChannel, ReminderChannel.sms);
    expect(loaded.messageLanguage, MessageLanguage.urdu);
    expect(loaded.tags, ['salaried', 'neighbour']);
    expect(loaded.balancePaisa, 120000);
    expect(loaded.lastPaymentAt, DateTime(2026, 12, 1, 10));
    expect(loaded.oldestUnpaidAt, isNull);
  });

  test('toMap does not save the id or the cached numbers', () {
    final Map<String, Object?> row = Customer(
      name: 'A',
      createdAt: date,
      balancePaisa: 99,
    ).toMap();
    expect(row.containsKey('id'), isFalse);
    expect(row.containsKey('balance_paisa'), isFalse);
  });

  test('copyWith changes only what is given, and can clear a field', () {
    final customer = Customer(
      id: 3,
      name: 'Ali',
      phone: '+923001234567',
      createdAt: date,
      creditLimitPaisa: 100000,
      tags: ['x'],
      balancePaisa: 5000,
    );
    final Customer edited = customer.copyWith(
      name: 'Ali Raza',
      phone: () => null,
    );

    expect(edited.id, 3);
    expect(edited.name, 'Ali Raza');
    expect(edited.phone, isNull); // cleared
    expect(edited.creditLimitPaisa, 100000); // kept
    expect(edited.tags, ['x']); // kept
    expect(edited.balancePaisa, 5000); // kept
  });
}
