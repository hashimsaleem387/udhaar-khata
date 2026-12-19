import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/money_format.dart';

/// Checks that amounts saved in paisa are shown correctly.
void main() {
  test('rupees to paisa', () {
    expect(rupeesToPaisa(0), 0);
    expect(rupeesToPaisa(500), 50000);
  });

  test('commas every 3 digits (amounts are in paisa)', () {
    expect(formatMoney(0), 'Rs 0');
    expect(formatMoney(50000), 'Rs 500');
    expect(formatMoney(100000), 'Rs 1,000');
    expect(formatMoney(1240000), 'Rs 12,400');
    expect(formatMoney(12400000), 'Rs 124,000');
    expect(formatMoney(125000000), 'Rs 1,250,000');
  });

  test('paisa digits only appear when needed', () {
    expect(formatMoney(1250), 'Rs 12.50');
    expect(formatMoney(5), 'Rs 0.05');
    expect(formatMoney(123456789), 'Rs 1,234,567.89');
  });

  test('negative amounts keep the minus sign', () {
    expect(formatMoney(-1240000), 'Rs -12,400');
    expect(formatMoney(-1250), 'Rs -12.50');
  });
}
