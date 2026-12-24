import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/utils/save_problem.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/promise_repository.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/screens/bulk_due_settings_screen.dart';
import 'package:udhaar_khata/screens/bulk_reminder_screen.dart';
import 'package:udhaar_khata/screens/customer_detail_screen.dart';
import 'package:udhaar_khata/screens/customer_form_screen.dart';
import 'package:udhaar_khata/screens/due_today_screen.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/screens/home_screen.dart';
import 'package:udhaar_khata/screens/privacy_settings_screen.dart';
import 'package:udhaar_khata/screens/promise_form_screen.dart';
import 'package:udhaar_khata/screens/reminder_history_screen.dart';
import 'package:udhaar_khata/screens/templates_screen.dart';
import 'package:udhaar_khata/services/settings_controller.dart';

import 'helpers.dart';

/// When the phone can't save or read: always a message, never a frozen
/// button, never typed text lost, and Retry really does it.
void main() {
  useTempKhata();

  Future<LedgerEntry> only(WidgetTester tester, Customer c) => real(
    tester,
    () async => (await LedgerRepository.instance.getEntries(
      c.id!,
      includeDeleted: true,
    )).single,
  );

  group('a failed action says so, and Retry does it', () {
    testWidgets('archive a customer', (tester) async {
      final Customer ali = await real(tester, savedCustomer);
      final repair = await real(tester, () => breakTable('customers'));
      await openScreen(tester, CustomerDetailScreen(customer: ali));
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('Archive'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Archive'));
      await settle(tester);
      expect(find.textContaining('Could not archive'), findsOneWidget);
      await tester.runAsync(repair);
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.text('Ali archived'), findsOneWidget);
      final Customer? now = await tester.runAsync(
        () async => (await CustomerRepository.instance.getCustomer(ali.id!))!,
      );
      expect(now!.isArchived, isTrue);
    });

    testWidgets('delete an entry, then Undo', (tester) async {
      final Customer ali = await real(tester, savedCustomer);
      await real(tester, () => savedEntry(ali, 700));
      Future<Future<void> Function()> breakIt() =>
          real(tester, () => breakTable('ledger_entries'));
      var repair = await breakIt();
      await openScreen(tester, CustomerDetailScreen(customer: ali));
      await tester.scrollUntilVisible(find.text('Udhaar given'), 200);
      await tester.tap(find.text('Udhaar given').first);
      await settle(tester);
      await tester.tap(find.text('Delete').first);
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Delete').last);
      await settle(tester);
      expect(find.textContaining('Could not delete'), findsOneWidget);
      expect((await only(tester, ali)).isDeleted, isFalse);

      await tester.runAsync(repair);
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect((await only(tester, ali)).isDeleted, isTrue);

      repair = await breakIt();
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.textContaining('Could not undo'), findsOneWidget);
      await tester.runAsync(repair);
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect((await only(tester, ali)).isDeleted, isFalse);
    });

    testWidgets('a switch in Settings goes back and says why', (tester) async {
      await tester.runAsync(SettingsController.instance.load);
      final bool before = SettingsController.instance.settings.blockScreenshots;
      await real(tester, () => breakTable('app_settings'));
      await openScreen(tester, const PrivacySettingsScreen());
      await tester.scrollUntilVisible(find.text('Block screenshots'), 200);
      await tester.tap(find.text('Block screenshots'));
      await settle(tester);
      expect(find.textContaining('Could not save this setting'), findsOne);
      expect(SettingsController.instance.settings.blockScreenshots, before);
    });
  });

  testWidgets('a form that can\'t save keeps everything typed', (tester) async {
    final repair = await real(tester, () => breakTable('customers'));
    await openScreen(tester, const CustomerFormScreen());
    await tester.enterText(find.byType(TextFormField).first, 'Long Name');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add customer'));
    await settle(tester);
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(find.text('Long Name'), findsOneWidget);
    await tester.runAsync(repair);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add customer'));
    await settle(tester);
    expect(find.text('open'), findsOneWidget, reason: 'saved and closed');
  });

  testWidgets('full storage is named, and the udhaar stays typed', (
    tester,
  ) async {
    final Customer ali = await real(tester, savedCustomer);
    await real(
      tester,
      () => breakTable('ledger_entries', message: 'database or disk is full'),
    );
    await openScreen(
      tester,
      EntryFormScreen(customer: ali, type: EntryType.creditGiven),
    );
    await tester.enterText(find.byType(TextFormField).first, '1234');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await settle(tester);
    expect(find.textContaining('storage is full'), findsOneWidget);
    expect(find.text('1234'), findsOneWidget);
  });

  test('which errors mean "storage full"', () {
    for (final String text in [
      'SqliteException(13): database or disk is full',
      'FileSystemException: No space left on device, errno = 28',
      'ENOSPC',
    ]) {
      expect(isStorageFull(Exception(text)), isTrue, reason: text);
    }
    expect(isStorageFull(Exception('UNIQUE constraint failed')), isFalse);
  });

  testWidgets('a failed permission question never stops a promise', (
    tester,
  ) async {
    // There is no Android here, so every question to its notifications
    // throws, as it can on a phone.
    final Customer ali = await real(tester, savedCustomer);
    await openScreen(tester, PromiseFormScreen(customer: ali));
    await tester.enterText(find.byType(TextFormField).first, '900');
    await tester.tap(find.textContaining('Kal').first);
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Save promise'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save promise'));
    await settle(tester, rounds: 25);
    expect(
      await tester.runAsync(
        () => PromiseRepository.instance.nextPendingFor(ali.id!),
      ),
      isNotNull,
    );
    expect(find.text('open'), findsOneWidget);
  });

  group('a list that can\'t be read never looks empty', () {
    for (final (String name, Widget screen, String table, String empty) in [
      ('home', const HomeScreen(), 'customers', 'No customers yet'),
      (
        'history',
        const ReminderHistoryScreen(),
        'reminders',
        'No reminders yet',
      ),
      (
        'templates',
        const TemplatesScreen(),
        'reminder_templates',
        'No templates',
      ),
      (
        'due today',
        const DueTodayScreen(),
        'reminders',
        'Nothing to send today',
      ),
      (
        'bulk reminders',
        const BulkReminderScreen(),
        'customers',
        'Nobody in this list',
      ),
      (
        'due settings',
        const BulkDueSettingsScreen(),
        'customers',
        'Nobody in this list',
      ),
    ]) {
      testWidgets(name, (tester) async {
        final db = await real(tester, () => AppDatabase.instance.database);
        Future<void> rename(String from, String to) => real(tester, () async {
          await db.execute('PRAGMA legacy_alter_table = ON');
          await db.execute('ALTER TABLE $from RENAME TO $to');
        });
        await rename(table, 'hidden');
        await openScreen(tester, screen);
        expect(find.textContaining('Could not load'), findsOneWidget);
        expect(find.text(empty), findsNothing);
        await rename('hidden', table);
        await tester.ensureVisible(find.text('Retry'));
        await tester.tap(find.text('Retry'));
        await settle(tester);
        expect(find.textContaining('Could not load'), findsNothing);
      });
    }
  });
}
