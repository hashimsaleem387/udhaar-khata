import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/widgets/quick_add_sheet.dart';

import 'helpers.dart';

Future<List<LedgerEntry>> entries(WidgetTester tester, Customer c) =>
    real(tester, () => LedgerRepository.instance.getEntries(c.id!));

/// A fast double tap on Save (a busy counter, a slow phone) must save
/// the udhaar ONCE. Both taps land before the screen can redraw.
void main() {
  useTempKhata();

  for (final EntryType type in [
    EntryType.creditGiven,
    EntryType.paymentReceived,
  ]) {
    testWidgets('entry form: two taps save one ${type.name}', (tester) async {
      final Customer ali = await real(tester, savedCustomer);
      await openScreen(tester, EntryFormScreen(customer: ali, type: type));
      await tester.enterText(find.byType(TextFormField).first, '500');
      await tester.pump();
      final Finder save = find.widgetWithText(ElevatedButton, 'Save');
      await tester.tap(save);
      await tester.tap(save, warnIfMissed: false);
      await settle(tester);
      expect(await entries(tester, ali), hasLength(1));
      // Only the form closed, not the page under it as well.
      expect(find.text('open'), findsOneWidget);
    });
  }

  testWidgets('entry form: "Cancel" on the warning lets you save again', (
    tester,
  ) async {
    final Customer ali = (await real(
      tester,
      savedCustomer,
    )).copyWith(creditLimitPaisa: () => 10000);
    await openScreen(
      tester,
      EntryFormScreen(customer: ali, type: EntryType.creditGiven),
    );
    await tester.enterText(find.byType(TextFormField).first, '500');
    await tester.pump();
    final Finder save = find.widgetWithText(ElevatedButton, 'Save');
    await tester.tap(save);
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(await entries(tester, ali), isEmpty);
    expect(find.text('500'), findsOneWidget, reason: 'nothing typed is lost');
    await tester.tap(save);
    await settle(tester);
    await tester.tap(find.text('Save anyway'));
    await settle(tester);
    expect(await entries(tester, ali), hasLength(1));
  });

  testWidgets('Quick add: two taps save one udhaar', (tester) async {
    final Customer ali = await real(tester, savedCustomer);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showQuickAdd(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('Ali'));
    await settle(tester);
    await tester.tap(find.text('Rs 500'));
    await tester.pump();
    final Finder save = find.text('Udhaar Diya');
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await settle(tester);
    expect(await entries(tester, ali), hasLength(1));
    expect(find.text('open'), findsOneWidget);
  });
}
