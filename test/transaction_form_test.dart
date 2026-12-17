import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/customer_transaction.dart';
import 'package:udhaar_khata/screens/transaction_form_screen.dart';

/// Tests the amount checks on the udhaar/payment form.
/// (Saving needs the phone's database, so these tests stop before that.)
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> openForm(WidgetTester tester, TransactionType type) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TransactionFormScreen(
          customer: Customer(
            id: 1,
            name: 'Zahid Khan',
            createdAt: DateTime(2026, 12, 17),
          ),
          type: type,
        ),
      ),
    );
  }

  testWidgets('title matches the type', (tester) async {
    await openForm(tester, TransactionType.got);
    expect(find.text('Payment received'), findsOneWidget);
    expect(find.text('Zahid Khan'), findsOneWidget);
  });

  testWidgets('empty amount shows an error', (tester) async {
    await openForm(tester, TransactionType.gave);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pump();
    expect(find.text('Please enter an amount'), findsOneWidget);
  });

  testWidgets('amount 0 shows an error', (tester) async {
    await openForm(tester, TransactionType.gave);
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pump();
    expect(find.text('Amount must be more than 0'), findsOneWidget);
  });

  testWidgets('letters and minus signs cannot be typed', (tester) async {
    await openForm(tester, TransactionType.gave);
    await tester.enterText(find.byType(TextFormField).first, '-5a0');
    // Only the digits are kept.
    expect(find.text('50'), findsOneWidget);
  });
}
