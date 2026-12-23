import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';

/// Tests the amount checks on the udhaar/payment form.
/// (Saving needs the phone's database, so these tests stop before that.)
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the Undo bar of the last entry never covers Save', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Last entry saved'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EntryFormScreen(
                      customer: Customer(
                        id: 1,
                        name: 'Ali',
                        createdAt: DateTime(2026),
                      ),
                      type: EntryType.creditGiven,
                    ),
                  ),
                );
              },
              child: const Text('Next entry'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Next entry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Last entry saved'), findsNothing);
    expect(find.text('Save').hitTestable(), findsOneWidget);
  });

  Future<void> openForm(WidgetTester tester, EntryType type) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EntryFormScreen(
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
    await openForm(tester, EntryType.paymentReceived);
    expect(find.text('Payment received'), findsOneWidget);
    expect(find.text('Zahid Khan'), findsOneWidget);
  });

  testWidgets('empty amount shows an error', (tester) async {
    await openForm(tester, EntryType.creditGiven);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pump();
    expect(find.text('Please enter an amount'), findsOneWidget);
  });

  testWidgets('amount 0 shows an error', (tester) async {
    await openForm(tester, EntryType.creditGiven);
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pump();
    expect(find.text('Amount must be more than 0'), findsOneWidget);
  });

  testWidgets('letters and minus signs cannot be typed', (tester) async {
    await openForm(tester, EntryType.creditGiven);
    await tester.enterText(find.byType(TextFormField).first, '-5a0');
    // Only the digits are kept.
    expect(find.text('50'), findsOneWidget);
  });
}
