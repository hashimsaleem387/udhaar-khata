import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/bad_debt.dart';
import 'package:udhaar_khata/services/quick_amount.dart';

/// Quick add's number pad and the bad-debt write-off.
void main() {
  group('number pad', () {
    String type(List<String> keys) =>
        keys.fold('', (text, key) => pressAmountKey(text, key));

    test('digits, 00 and backspace', () {
      expect(type(['5']), '5');
      expect(type(['5', doubleZeroKey]), '500');
      expect(type(['1', '2', backspaceKey]), '1');
      expect(type([backspaceKey]), '');
    });

    test('no leading zeros', () {
      expect(type(['0']), '');
      expect(type(['0', '7']), '7');
      expect(type([doubleZeroKey, '3']), '3');
    });

    test('at most 7 digits, and other keys are ignored', () {
      expect(type(['9', '9', '9', '9', '9', '9', '9', '9']), '9999999');
      expect(type(['1', 'x', '.']), '1');
    });

    test('rupees from the text', () {
      expect(amountRupees(''), 0);
      expect(amountRupees('1500'), 1500);
    });

    test('customers with the latest entry come first', () {
      final List<(String, DateTime?)> people = [
        ('Bilal', null),
        ('ali', DateTime(2026, 12, 1)),
        ('Zahid', DateTime(2026, 12, 19)),
        ('Asif', null),
      ];
      final List<String> order = recentFirst(
        people,
        lastActivity: (p) => p.$2,
        name: (p) => p.$1,
      ).map((p) => p.$1).toList();
      expect(order, ['Zahid', 'ali', 'Asif', 'Bilal']);
    });
  });

  group('bad debt', () {
    test('a part amount must be more than 0 and not above the balance', () {
      expect(validateWriteOffRupees('', 50000), isNotNull);
      expect(validateWriteOffRupees('0', 50000), isNotNull);
      expect(validateWriteOffRupees('501', 50000), contains('Rs 500'));
      expect(validateWriteOffRupees('500', 50000), isNull);
      expect(validateWriteOffRupees(' 200 ', 50000), isNull);
    });

    test('the write-off entry keeps the reason', () {
      final LedgerEntry e = writeOffEntry(
        customerId: 3,
        amountPaisa: 50000,
        reason: ' moved away ',
        now: DateTime(2026, 12, 20),
      );
      expect(e.type, EntryType.writeOff);
      expect(e.signedAmountPaisa, -50000);
      expect(e.note, 'Bad debt: moved away');
      expect(
        writeOffEntry(
          customerId: 3,
          amountPaisa: 1,
          reason: '',
          now: DateTime(2026),
        ).note,
        'Bad debt',
      );
    });

    test('withId keeps everything else', () {
      final LedgerEntry e = writeOffEntry(
        customerId: 3,
        amountPaisa: 50000,
        reason: 'x',
        now: DateTime(2026, 12, 20),
      ).withId(42);
      expect(e.id, 42);
      expect(e.customerId, 3);
      expect(e.note, 'Bad debt: x');
    });
  });
}
