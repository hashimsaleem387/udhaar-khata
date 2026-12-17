import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/screens/customer_form_screen.dart';

/// Tests the field checks on the customer form.
/// (Saving needs the phone's database, so these tests stop before that.)
void main() {
  // Tests have no internet: don't download the Inter font.
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  /// Shows the form inside a MaterialApp, like the real app does.
  Future<void> openForm(WidgetTester tester, {Customer? customer}) async {
    await tester.pumpWidget(
      MaterialApp(home: CustomerFormScreen(customer: customer)),
    );
  }

  testWidgets('empty name shows an error', (tester) async {
    await openForm(tester);

    // Type only spaces, then press the button.
    await tester.enterText(find.byType(TextFormField).first, '   ');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add customer'));
    await tester.pump(); // redraw so the error appears

    expect(find.text('Please enter a name'), findsOneWidget);
  });

  testWidgets('wrong phone shows an error', (tester) async {
    await openForm(tester);

    await tester.enterText(find.byType(TextFormField).first, 'Zahid Khan');
    await tester.enterText(find.byType(TextFormField).last, '12345');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add customer'));
    await tester.pump();

    expect(
      find.text('Enter a mobile number like 0300-1234567'),
      findsOneWidget,
    );
    expect(find.text('Please enter a name'), findsNothing);
  });

  testWidgets('edit mode starts filled in', (tester) async {
    await openForm(
      tester,
      customer: Customer(
        id: 1,
        name: 'Zahid Khan',
        phone: '0300-1234567',
        createdAt: DateTime(2026, 12, 17),
      ),
    );

    expect(find.text('Edit customer'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);

    // Read the text inside each field. (We don't use find.text for the
    // phone, because the grey hint "0300-1234567" would match too.)
    String fieldText(Finder field) =>
        tester.widget<TextFormField>(field).controller!.text;
    expect(fieldText(find.byType(TextFormField).first), 'Zahid Khan');
    expect(fieldText(find.byType(TextFormField).last), '0300-1234567');
  });
}
