import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/pakistani_phone.dart';

/// Checks that phone numbers are accepted, rejected and tidied correctly.
void main() {
  test('different ways of typing the same number all become 0300-1234567', () {
    const List<String> inputs = [
      '03001234567',
      '0300-1234567',
      '0300 1234567',
      ' 0300-123-4567 ',
      '+923001234567',
      '923001234567',
      '+92 300 1234567',
    ];
    for (final String input in inputs) {
      // `reason` is printed if this check fails, so we know which input.
      expect(PakistaniPhone.normalize(input), '0300-1234567', reason: input);
    }
  });

  test('wrong numbers are rejected (null)', () {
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
    }
  });
}
