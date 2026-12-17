import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/money_format.dart';

/// Checks that rupee amounts get commas in the right places.
void main() {
  test('commas every 3 digits', () {
    expect(formatRupees(0), 'Rs 0');
    expect(formatRupees(500), 'Rs 500');
    expect(formatRupees(1000), 'Rs 1,000');
    expect(formatRupees(12400), 'Rs 12,400');
    expect(formatRupees(124000), 'Rs 124,000');
    expect(formatRupees(1250000), 'Rs 1,250,000');
  });

  test('negative amounts keep the minus sign', () {
    expect(formatRupees(-12400), 'Rs -12,400');
  });
}
