import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/core/theme/app_theme.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/entry_item.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/data/khata_merge.dart';
import 'package:udhaar_khata/screens/app_shell.dart';
import 'package:udhaar_khata/screens/first_customer_guide.dart';
import 'package:udhaar_khata/screens/my_shops_screen.dart';
import 'package:udhaar_khata/screens/shop_form_screen.dart';
import 'package:udhaar_khata/screens/shop_sync_screen.dart';
import 'package:udhaar_khata/screens/sign_in_screen.dart';
import 'package:udhaar_khata/widgets/khata_compare_table.dart';
import 'package:udhaar_khata/screens/backup_screen.dart';
import 'package:udhaar_khata/screens/bulk_due_settings_screen.dart';
import 'package:udhaar_khata/screens/bulk_reminder_screen.dart';
import 'package:udhaar_khata/screens/customer_analytics_screen.dart';
import 'package:udhaar_khata/screens/customer_detail_screen.dart';
import 'package:udhaar_khata/screens/customer_form_screen.dart';
import 'package:udhaar_khata/screens/customer_settings_screen.dart';
import 'package:udhaar_khata/screens/due_today_screen.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/screens/new_reminder_screen.dart';
import 'package:udhaar_khata/screens/privacy_settings_screen.dart';
import 'package:udhaar_khata/screens/promise_form_screen.dart';
import 'package:udhaar_khata/screens/reminder_history_screen.dart';
import 'package:udhaar_khata/screens/reminder_rules_screen.dart';
import 'package:udhaar_khata/screens/shop_details_screen.dart';
import 'package:udhaar_khata/screens/templates_screen.dart';
import 'package:udhaar_khata/services/settings_controller.dart';
import 'package:udhaar_khata/widgets/entry_details_sheet.dart';
import 'package:udhaar_khata/widgets/quick_add_sheet.dart';

/// Opens every screen with a busy khata (200+ customers, long names,
/// big amounts, itemized udhaar, promises) on a SMALL phone (360 dp)
/// with normal, large and very large text. Any overflow (the yellow and
/// black stripes) fails the test.
///
/// The database is a real SQLite file in a temp folder. The "no isolate"
/// version runs inside the test's fake clock, so screens load normally.
void main() {
  late Directory tempDir;
  late Customer busy;
  late LedgerEntry itemized;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    sqfliteFfiInit();
    tempDir = Directory.systemTemp.createTempSync('udhaar_audit_');
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(tempDir.path);

    final CustomerRepository customers = CustomerRepository.instance;
    final LedgerRepository ledger = LedgerRepository.instance;
    final DateTime now = DateTime.now();

    // The worst case: a very long name, a huge balance, itemized udhaar,
    // an edit, a promise, and old overdue udhaar.
    final int busyId = await customers.insertCustomer(
      Customer(
        name: 'Muhammad Abdul Rehman Qureshi (Rickshaw Wala, Gali No. 4)',
        phone: '+923001234567',
        createdAt: now.subtract(const Duration(days: 400)),
      ),
    );
    await ledger.addEntry(
      LedgerEntry(
        customerId: busyId,
        type: EntryType.creditGiven,
        amountPaisa: 12500000,
        createdAt: now.subtract(const Duration(days: 90)),
        note: 'Wedding season stock, will pay after harvest, said his son',
        items: const [
          EntryItem(
            text: 'Basmati rice super kernel 10kg',
            pricePaisa: 8500000,
          ),
          EntryItem(text: 'Desi ghee 2kg', pricePaisa: 4000000),
        ],
      ),
    );
    await ledger.addEntry(
      LedgerEntry(
        customerId: busyId,
        type: EntryType.paymentReceived,
        amountPaisa: 2500000,
        createdAt: now.subtract(const Duration(days: 30)),
      ),
      promise: null,
    );
    await ledger.addEntry(
      LedgerEntry(
        customerId: busyId,
        type: EntryType.creditGiven,
        amountPaisa: 99999900,
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
      promise: PaymentPromise(
        customerId: busyId,
        amountPaisa: 99999900,
        promisedAt: now.add(const Duration(days: 5)),
        createdAt: now,
      ),
    );
    busy = (await customers.getCustomer(busyId))!;
    itemized = (await ledger.getEntries(
      busyId,
    )).firstWhere((e) => e.isItemized);

    // 220 more customers with some udhaar each.
    for (int i = 0; i < 220; i++) {
      final int id = await customers.insertCustomer(
        Customer(
          name:
              'Customer number $i ${i.isEven ? 'with a longer family name' : ''}',
          phone: i % 3 == 0 ? null : '+92300${(1000000 + i).toString()}',
          createdAt: now.subtract(Duration(days: 200 - i % 200)),
        ),
      );
      await ledger.addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.creditGiven,
          amountPaisa: (i + 1) * 12345,
          createdAt: now.subtract(Duration(days: i % 60)),
        ),
      );
      if (i % 4 == 0) {
        await ledger.addEntry(
          LedgerEntry(
            customerId: id,
            type: EntryType.paymentReceived,
            amountPaisa: (i + 1) * 5000,
            createdAt: now.subtract(Duration(days: i % 20)),
          ),
        );
      }
    }
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {
      // Windows may still hold the file; the temp folder is cleaned later.
    }
  });

  /// Shows `screen` on a 360 x 760 dp phone with text at `scale`, lets it
  /// load, and fails on any overflow.
  /// True = the screens are drawn in the dark look.
  bool darkLook = false;

  /// Phone width in dp: 360 is common; 320 is an old or very cheap phone.
  double phoneWidth = 360;

  Future<void> check(WidgetTester tester, Widget screen, double scale) async {
    tester.view.physicalSize = Size(phoneWidth * 3, 760 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Print where each problem happened (file and line), then report it
    // as usual.
    final void Function(FlutterErrorDetails)? usual = FlutterError.onError;
    FlutterError.onError = (details) {
      final Set<String> places = details
          .toString()
          .split('\n')
          .where((l) => l.contains('/lib/'))
          .toSet();
      debugPrint('PLACE ${places.join(' | ')}');
      usual?.call(details);
    };
    addTearDown(() => FlutterError.onError = usual);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forDark(darkLook),
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: app!,
        ),
        home: screen,
      ),
    );
    await letLoad(tester);
    expectNoProblem(tester);
  }

  final Map<String, Widget Function()> screens = {
    'Customer khata': () => CustomerDetailScreen(customer: busy),
    'Customer settings': () => CustomerSettingsScreen(customer: busy),
    'Customer analytics': () => CustomerAnalyticsScreen(customer: busy),
    'Edit customer': () => CustomerFormScreen(customer: busy),
    'Udhaar form': () =>
        EntryFormScreen(customer: busy, type: EntryType.creditGiven),
    'Payment form': () =>
        EntryFormScreen(customer: busy, type: EntryType.paymentReceived),
    'Promise form': () => PromiseFormScreen(customer: busy),
    'Due today': () => const DueTodayScreen(),
    'Reminder history': () => const ReminderHistoryScreen(),
    'New reminder': () => NewReminderScreen(customer: busy),
    'Bulk reminders': () => const BulkReminderScreen(),
    'Bulk due settings': () => const BulkDueSettingsScreen(),
    'Reminder rules': () => const ReminderRulesScreen(),
    'Templates': () => const TemplatesScreen(),
    'Privacy settings': () => const PrivacySettingsScreen(),
    'Backup': () => const BackupScreen(),
    'Shop details': () => const ShopDetailsScreen(),
    'Sign in': () => const SignInScreen(),
    'My shops': () => const MyShopsScreen(),
    'Shop & staff': () => const ShopSyncScreen(),
    'Create a shop': () => const ShopFormScreen(),
    'First customer guide': () => const FirstCustomerGuide(),
    'Khata numbers side by side': () => const Scaffold(
      body: KhataCompareTable(
        columns: {
          'Before': _bigKhata,
          'In shop': _bigKhata,
          'In cloud': _bigKhata,
        },
      ),
    ),
  };

  // Every screen in the light look, and again in the dark look:
  // amounts hidden (blurred pills) and amounts shown (the real, wider
  // numbers). Dark changes only colours, so it skips text x1.3. Then
  // once more on a narrow 320 dp phone.
  for (final (bool dark, double width) in [
    (false, 360.0),
    (true, 360.0),
    (false, 320.0), // a small, old phone
  ]) {
    for (final bool hidden in [true, false]) {
      for (final double scale
          in dark
              ? [1.0, 2.0]
              : width < 360
              ? [1.0, 1.3]
              : [1.0, 1.3, 2.0]) {
        group(
          '${width < 360 ? '320dp, ' : ''}${dark ? 'DARK, ' : ''}${hidden ? 'hidden' : 'shown'} amounts, text x$scale',
          () {
            setUp(() {
              darkLook = dark;
              phoneWidth = width;
              return setHideAmounts(hidden);
            });

            audit('main tabs', (tester) async {
              await check(tester, const AppShell(), scale);
              // Home really shows the customers (not a loading spinner).
              // At bigger text (or on a narrow phone) the list starts below
              // the fold, so only here.
              if (scale == 1.0 && width == 360) {
                expect(find.textContaining('Muhammad Abdul'), findsWidgets);
              }
              for (final String tab in [
                'Customers',
                'Reminders',
                'Analytics',
                'Settings',
              ]) {
                await tester.tap(find.text(tab).last);
                await letLoad(tester);
                expectNoProblem(tester, tab);
              }
            });

            for (final MapEntry<String, Widget Function()> s
                in screens.entries) {
              audit(s.key, (tester) async {
                await check(tester, s.value(), scale);
              });
            }

            audit('Customer khata shows its history', (tester) async {
              await check(tester, CustomerDetailScreen(customer: busy), scale);
              // (The history is below the header; scrolling to the items
              // button below also proves it loaded.)
              // Open the items of the itemized udhaar.
              await tester.scrollUntilVisible(
                find.byIcon(Icons.expand_more),
                200,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.tap(find.byIcon(Icons.expand_more));
              await letLoad(tester);
              expectNoProblem(tester, 'items open');
            });

            audit('Quick add: picker, then the amount sheet', (tester) async {
              await check(tester, opener(showQuickAdd), scale);
              await tester.tap(find.text('open'));
              await letLoad(tester);
              expectNoProblem(tester, 'picker');
              expect(find.text('Add new customer'), findsOneWidget);
              await tester.enterText(find.byType(TextField), 'Muhammad');
              await letLoad(tester);
              await tester.tap(find.textContaining('Muhammad Abdul').last);
              await letLoad(tester);
              expectNoProblem(tester, 'amount sheet');
              expect(find.text('Udhaar Diya'), findsOneWidget);
            });

            audit('Entry details sheet', (tester) async {
              await check(
                tester,
                opener(
                  (context) => showEntryDetails(
                    context,
                    entry: itemized,
                    privacyId: 'customer:${busy.id}',
                  ),
                ),
                scale,
              );
              await tester.tap(find.text('open'));
              await letLoad(tester);
              expectNoProblem(tester, 'details');
            });
          },
        );
      }
    }
  }
}

const KhataTotals _bigKhata = KhataTotals(
  customers: 12345,
  entries: 1234567,
  balancePaisa: 123456789000,
);

/// A blank page with one button that opens a sheet.
Widget opener(void Function(BuildContext) open) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () => open(context),
        child: const Text('open'),
      ),
    ),
  ),
);

/// Lets a screen load. The test database lives on the real clock, so
/// real time must pass (runAsync) between the test's frames.
Future<void> letLoad(WidgetTester tester) async {
  for (int i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Turns "Hide amounts" on or off for the next test.
Future<void> setHideAmounts(bool hidden) => SettingsController.instance.update(
  SettingsController.instance.settings.copyWith(hideAmountsByDefault: hidden),
);

/// Fails if the screen reported a problem, and prints WHERE it was
/// (the file and line of the widget that overflowed).
void expectNoProblem(WidgetTester tester, [String? where]) {
  final Object? problem = tester.takeException();
  if (problem is FlutterError) {
    final List<String> places = problem
        .toStringDeep()
        .split('\n')
        .where((l) => l.contains('/lib/'))
        .toSet()
        .toList();
    debugPrint('PROBLEM ${where ?? ''}: ${problem.message.split('\n').first}');
    for (final String p in places) {
      debugPrint('  AT $p');
    }
  }
  expect(problem, isNull, reason: where);
}

/// A test that cleans up after itself: the screen is closed and any
/// database work it started is allowed to finish, so it can't block
/// the next test.
void audit(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await letLoad(tester);
    }
  });
}
