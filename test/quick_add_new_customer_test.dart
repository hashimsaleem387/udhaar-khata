import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/services/customer_directory.dart';
import 'package:udhaar_khata/widgets/customer_picker_sheet.dart';

/// Quick add: "+ Add new customer" and "Add 'Asif' as new customer".
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('search text becomes a name or a phone', () {
    expect(newCustomerPrefill('  asif   butt '), (
      name: 'Asif Butt',
      phone: '',
    ));
    expect(newCustomerPrefill('0300 1234567'), (
      name: '',
      phone: '0300 1234567',
    ));
    expect(newCustomerPrefill('+92-300'), (name: '', phone: '+92-300'));
    expect(newCustomerPrefill('Shop 12'), (name: 'Shop 12', phone: ''));
    expect(newCustomerPrefill('   '), (name: '', phone: ''));
    expect(newCustomerPrefill('-'), (name: '-', phone: ''));
  });

  Future<void> openPicker(
    WidgetTester tester, {
    bool allowAddNew = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showCustomerPicker(context, allowAddNew: allowAddNew),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    // The customer list can't load in a test (no database): it shows
    // an empty list, which is what we want here.
    await tester.pumpAndSettle();
  }

  testWidgets('"Add new customer" is at the top', (tester) async {
    await openPicker(tester);
    expect(find.text('Add new customer'), findsOneWidget);
  });

  testWidgets('not shown when adding is not allowed', (tester) async {
    await openPicker(tester, allowAddNew: false);
    expect(find.text('Add new customer'), findsNothing);
  });

  testWidgets('a search with no match offers to add it, prefilled', (
    tester,
  ) async {
    await openPicker(tester);
    await tester.enterText(find.byType(TextField), 'asif');
    await tester.pumpAndSettle();
    expect(find.text("Add 'asif' as new customer"), findsOneWidget);
    expect(find.text('Add new customer'), findsNothing);

    await tester.tap(find.text("Add 'asif' as new customer"));
    await tester.pumpAndSettle();
    // The Add customer form opens with the name filled in.
    expect(find.text('Add customer'), findsWidgets);
    expect(find.widgetWithText(TextFormField, 'Asif'), findsOneWidget);
  });
}
