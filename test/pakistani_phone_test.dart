import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/pakistani_phone.dart';

/// Checks that phone numbers are accepted, rejected and tidied correctly.
void main() {
  // Different ways of typing the same number.
  const List<String> sameNumber = [
    '03001234567',
    '0300-1234567',
    '0300 1234567',
    ' 0300-123-4567 ',
    '+923001234567',
    '923001234567',
    '+92 300 1234567',
  ];

  test('every style is SAVED as +923001234567', () {
    for (final String input in sameNumber) {
      // `reason` is printed if this check fails, so we know which input.
      expect(PakistaniPhone.normalize(input), '+923001234567', reason: input);
      expect(PakistaniPhone.isValid(input), isTrue, reason: input);
    }
  });

  test('every style is SHOWN as 0300-1234567', () {
    for (final String input in sameNumber) {
      expect(PakistaniPhone.display(input), '0300-1234567', reason: input);
    }
  });

  test('wa.me format is 923001234567', () {
    for (final String input in sameNumber) {
      expect(PakistaniPhone.toInternational(input), '923001234567');
    }
  });

  test('wrong numbers are rejected', () {
    const List<String> inputs = [
      '',
      '0300123456', // 10 digits: one missing
      '030012345678', // 12 digits: one extra
      '04235761234', // Lahore landline, not a mobile
      '13001234567', // doesn't start with 0
      'abcdefghijk', // not digits
    ];
    for (final String input in inputs) {
      expect(PakistaniPhone.normalize(input), isNull, reason: input);
      expect(PakistaniPhone.toInternational(input), isNull, reason: input);
      expect(PakistaniPhone.isValid(input), isFalse, reason: input);
    }
  });

  test('a number that cannot be read is shown as it was saved', () {
    expect(PakistaniPhone.display('12345'), '12345');
  });
}
