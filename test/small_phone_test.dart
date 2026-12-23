import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/core/theme/app_theme.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/reminder.dart';
import 'package:udhaar_khata/models/reminder_channel.dart';
import 'package:udhaar_khata/models/reminder_item.dart';
import 'package:udhaar_khata/screens/analytics_customers_screen.dart';
import 'package:udhaar_khata/screens/app_shell.dart';
import 'package:udhaar_khata/screens/backup_screen.dart';
import 'package:udhaar_khata/screens/customer_detail_screen.dart';
import 'package:udhaar_khata/screens/customer_form_screen.dart';
import 'package:udhaar_khata/screens/customer_settings_screen.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/screens/first_customer_guide.dart';
import 'package:udhaar_khata/screens/my_shops_screen.dart';
import 'package:udhaar_khata/screens/new_reminder_screen.dart';
import 'package:udhaar_khata/screens/promise_form_screen.dart';
import 'package:udhaar_khata/screens/send_queue_screen.dart';
import 'package:udhaar_khata/screens/shop_details_screen.dart';
import 'package:udhaar_khata/screens/shop_form_screen.dart';
import 'package:udhaar_khata/screens/shop_sync_screen.dart';
import 'package:udhaar_khata/screens/sign_in_screen.dart';
import 'package:udhaar_khata/screens/template_form_screen.dart';
import 'package:udhaar_khata/services/analytics_loader.dart';
import 'package:udhaar_khata/services/analytics_period.dart';
import 'package:udhaar_khata/services/analytics_service.dart';
import 'package:udhaar_khata/widgets/bad_debt_dialog.dart';
import 'package:udhaar_khata/widgets/confirm_dialog.dart';
import 'package:udhaar_khata/widgets/customer_picker_sheet.dart';
import 'package:udhaar_khata/widgets/join_shop_dialog.dart';
import 'package:udhaar_khata/widgets/quick_add_sheet.dart';
import 'package:udhaar_khata/widgets/reason_dialog.dart';

/// The smallest phones: 320 x 568 dp, with normal and very large text,
/// with and without the keyboard open. (screen_audit_test covers bigger
/// phones with a busy khata.) Any overflow fails.
void main() {
  late Directory tempDir;
  late Customer customer;
  late AnalyticsReport report;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    sqfliteFfiInit();
    tempDir = Directory.systemTemp.createTempSync('udhaar_small_');
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(tempDir.path);
    final DateTime now = DateTime.now();
    for (int i = 0; i < 8; i++) {
      final int id = await CustomerRepository.instance.insertCustomer(
        Customer(
          name: 'Muhammad Abdul Rehman Qureshi (Rickshaw Wala, Gali No. $i)',
          phone: '+92300123456$i',
          createdAt: now.subtract(const Duration(days: 100)),
        ),
      );
      await LedgerRepository.instance.addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.creditGiven,
          amountPaisa: 99999900,
          createdAt: now.subtract(Duration(days: 60 - i)),
          note: 'Wedding season stock, will pay after harvest',
        ),
      );
    }
    customer = (await CustomerRepository.instance.getCustomer(1))!;
    report = await loadAnalyticsReport(
      Period(DateTime(now.year), DateTime(now.year + 1)),
    );
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {
      // Windows may still hold the file; the temp folder is cleaned later.
    }
  });

  Future<void> load(WidgetTester tester) async {
    for (int i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void small(String name, Future<void> Function(WidgetTester, double) body) {
    for (final double scale in [1.0, 1.3, 2.0]) {
      testWidgets('320 x 568, text x$scale: $name', (tester) async {
        tester.view.physicalSize = const Size(640, 1136);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        try {
          await body(tester, scale);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await load(tester);
        }
      });
    }
  }

  Future<void> show(WidgetTester tester, Widget screen, double scale) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: app!,
        ),
        home: screen,
      ),
    );
    await load(tester);
    expect(tester.takeException(), isNull);
  }

  /// A phone keyboard covers about half of a small screen.
  Future<void> openKeyboard(WidgetTester tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 270 * 2);
    await load(tester);
    expect(tester.takeException(), isNull, reason: 'keyboard open');
  }

  ReminderItem reminder() => ReminderItem(
    Reminder(
      id: 1,
      customerId: customer.id!,
      scheduledAt: DateTime.now(),
      channel: ReminderChannel.values.first,
      renderedMessage: 'Assalam o Alaikum, aap ka udhaar Rs 999,999 hai. ' * 6,
      kind: ReminderKind.overdue,
    ),
    customer,
  );

  small('main tabs', (tester, scale) async {
    await show(tester, const AppShell(), scale);
    for (final String tab in [
      'Customers',
      'Reminders',
      'Analytics',
      'Settings',
    ]) {
      await tester.tap(find.text(tab).last);
      await load(tester);
      expect(tester.takeException(), isNull, reason: tab);
      await openKeyboard(tester); // e.g. searching customers
      tester.view.resetViewInsets();
      await load(tester);
    }
  });

  final Map<String, Widget Function()> screens = {
    'sign in': () => const SignInScreen(),
    'my shops': () => const MyShopsScreen(),
    'create a shop': () => const ShopFormScreen(),
    'shop and staff': () => const ShopSyncScreen(),
    'shop details': () => const ShopDetailsScreen(),
    'first customer guide': () => const FirstCustomerGuide(),
    'backup': () => const BackupScreen(),
    'customer khata': () => CustomerDetailScreen(customer: customer),
    'customer settings': () => CustomerSettingsScreen(customer: customer),
    'new customer': () => const CustomerFormScreen(),
    'udhaar form': () =>
        EntryFormScreen(customer: customer, type: EntryType.creditGiven),
    'payment form': () =>
        EntryFormScreen(customer: customer, type: EntryType.paymentReceived),
    'promise form': () => PromiseFormScreen(customer: customer),
    'new reminder': () => NewReminderScreen(customer: customer),
    'message template': () => const TemplateFormScreen(),
    'send queue': () => SendQueueScreen(
      title: 'Bulk: everyone who is overdue',
      items: [reminder(), reminder()],
      alreadySent: 120,
      total: 122,
    ),
    'analytics list': () => AnalyticsCustomersScreen(
      title: 'Customers who are more than 90 days late',
      customerIds: const [1, 2, 3],
      report: report,
      details: const {1: 'Rs 999,999 overdue for 120 days'},
    ),
  };
  for (final MapEntry<String, Widget Function()> s in screens.entries) {
    small(s.key, (tester, scale) async {
      await show(tester, s.value(), scale);
      await openKeyboard(tester);
    });
  }

  final Map<String, void Function(BuildContext)> popups = {
    'join code': askJoinCode,
    'sign out question': confirmSignOut,
    'delete shop question': (context) => showConfirmDialog(
      context,
      title: 'Delete Al-Madina General Store and Traders?',
      message:
          'The shop closes for you and all staff, on every phone. You can '
          'bring it back from "My shops"; staff must then join again.',
      confirmText: 'Delete shop',
      isDanger: true,
    ),
    'reason': (context) => showReasonDialog(
      context,
      title: 'Delete this entry?',
      message: 'It is hidden from the khata, but stays in the history.',
      confirmText: 'Delete',
      required: true,
    ),
    'bad debt': (context) => showBadDebtDialog(
      context,
      customerName: customer.name,
      balancePaisa: 99999900,
    ),
    'customer picker': (context) =>
        showCustomerPicker(context, allowAddNew: true),
    'quick add': showQuickAdd,
  };
  for (final MapEntry<String, void Function(BuildContext)> p
      in popups.entries) {
    small(p.key, (tester, scale) async {
      await show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => p.value(context),
              child: const Text('open'),
            ),
          ),
        ),
        scale,
      );
      await tester.tap(find.text('open'));
      await load(tester);
      expect(tester.takeException(), isNull, reason: 'open');
      await openKeyboard(tester);
    });
  }
}
