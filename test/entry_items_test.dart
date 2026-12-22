import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/entry_item.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/services/item_suggestions.dart';
import 'package:udhaar_khata/services/pdf_export.dart';
import 'package:udhaar_khata/services/receipt.dart';

/// Tests for itemized udhaar: suggestions, totals, receipt, PDF lines,
/// and the "Items" side of the form.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  const EntryItem ghee = EntryItem(text: 'Ghee 2kg', pricePaisa: 100000);
  const EntryItem sugar = EntryItem(text: 'Sugar 5kg', pricePaisa: 65000);

  group('suggestions', () {
    test('most used first, newest spelling kept, blanks skipped', () {
      final List<String> ranked = rankItemTexts([
        // Newest entry first.
        [const EntryItem(text: 'ghee 2kg', pricePaisa: 1), sugar],
        [ghee, const EntryItem(text: '  ', pricePaisa: 5)],
        [ghee],
      ]);
      expect(ranked, ['ghee 2kg', 'Sugar 5kg']);
    });

    test('starts-with first, then word match, exact match hidden', () {
      const List<String> known = ['Sugar 5kg', 'Ghee 2kg', 'Ghee 1kg', 'Sooji'];
      expect(matchItemTexts(known, 'gh'), ['Ghee 2kg', 'Ghee 1kg']);
      expect(matchItemTexts(known, '2kg'), ['Ghee 2kg']);
      expect(matchItemTexts(known, 's'), ['Sugar 5kg', 'Sooji']);
      expect(matchItemTexts(known, 'sooji'), isEmpty);
      expect(matchItemTexts(known, ''), isEmpty);
      expect(matchItemTexts(known, 'g', limit: 1), ['Ghee 2kg']);
    });
  });

  test('total and names', () {
    expect(EntryItem.totalOf([ghee, sugar]), 165000);
    expect(EntryItem.namesOf([ghee, sugar]), 'Ghee 2kg, Sugar 5kg');
  });

  test('receipt lists the items first', () {
    expect(
      receiptMessage(
        type: EntryType.creditGiven,
        amountPaisa: 165000,
        newBalancePaisa: 500000,
        shopName: 'Kohasar Mart',
        items: [ghee, sugar],
      ),
      'Ghee 2kg - Rs 1,000\n'
      'Sugar 5kg - Rs 650\n'
      'Rs 1,650 udhaar add hua · New balance Rs 5,000 · Kohasar Mart',
    );
  });

  test('PDF statement shows each item under the entry', () {
    final List<StatementLine> lines = statementLines([
      LedgerEntry(
        id: 1,
        customerId: 1,
        type: EntryType.creditGiven,
        amountPaisa: 165000,
        note: 'Sent with son',
        createdAt: DateTime(2026, 12, 20),
        items: const [ghee, sugar],
      ),
    ]);
    expect(
      lines.single.details,
      'Udhaar given · Sent with son\n'
      '  Ghee 2kg  Rs 1,000\n'
      '  Sugar 5kg  Rs 650',
    );
  });

  group('form, Items side', () {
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
      await tester.pump();
    }

    testWidgets('payments have no Total | Items switch', (tester) async {
      await openForm(tester, EntryType.paymentReceived);
      expect(find.text('Items'), findsNothing);
    });

    testWidgets('typing items adds up the total', (tester) async {
      await openForm(tester, EntryType.creditGiven);
      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item 1'),
        'Ghee 2kg',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price').first,
        '1000',
      );
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item 2'),
        'Sugar 5kg',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price').last,
        '650',
      );
      await tester.pump();

      expect(find.text('Rs 1,650'), findsOneWidget);
      expect(find.text('Total · 2 items'), findsOneWidget);

      // Back to Total: the amount box takes the items' total.
      await tester.tap(find.text('Total').first);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, '1650'), findsOneWidget);
    });

    testWidgets('a half-filled item row shows an error', (tester) async {
      await openForm(tester, EntryType.creditGiven);
      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item 1'),
        'Ghee',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pump();
      expect(find.text('Price?'), findsOneWidget);
    });

    testWidgets('no items at all: asks for one', (tester) async {
      await openForm(tester, EntryType.creditGiven);
      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pump();
      expect(find.text('Add at least one item with its price'), findsOneWidget);
    });

    testWidgets('swipe removes a row, Undo brings it back', (tester) async {
      await openForm(tester, EntryType.creditGiven);
      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item 1'),
        'Ghee 2kg',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price').first,
        '1000',
      );
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item 2'),
        'Eggs 12',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price').last,
        '400',
      );
      await tester.pump();
      expect(find.text('Rs 1,400'), findsOneWidget);

      // Swipe the first row away (starting outside the text boxes).
      await tester.drag(
        find.byTooltip('Remove item').first,
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ghee 2kg'), findsNothing);
      expect(find.text('Rs 400'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Ghee 2kg'), findsOneWidget);
      expect(find.text('Rs 1,400'), findsOneWidget);

      // The cross button removes the second row.
      await tester.tap(find.byTooltip('Remove item').last);
      await tester.pumpAndSettle();
      expect(find.text('Eggs 12'), findsNothing);
      expect(find.text('Rs 1,000'), findsOneWidget);
    });
  });
}
