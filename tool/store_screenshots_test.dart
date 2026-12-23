import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:udhaar_khata/screens/app_shell.dart';
import 'package:udhaar_khata/screens/customer_detail_screen.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/services/settings_controller.dart';

/// Draws the Play Store screenshots: the app's real screens with made-up
/// customers, 1080 x 1920.
///   flutter test --update-goldens tool/store_screenshots_test.dart
void main() {
  late Directory folder;
  late Customer first;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    final String flutter = Platform.environment['FLUTTER_ROOT']!;
    final Uint8List icons = File(
      '$flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    ).readAsBytesSync();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(Future.value(ByteData.sublistView(icons)))).load();
    sqfliteFfiInit();
    folder = Directory.systemTemp.createTempSync('udhaar_store_');
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(folder.path);
    final DateTime now = DateTime.now();
    const List<(String, int, int, int)> people = [
      // name, udhaar in rupees, days ago, paid back
      ('Sample Traders', 18500, 21, 14000),
      ('Demo Bakery', 6200, 3, 5000),
      ('Example Tailor', 2400, 12, 0),
      ('Test Electric Store', 9800, 35, 4000),
      ('Sample Family 1', 1350, 1, 0),
      ('Sample Family 2', 3100, 6, 3100),
      ('Demo Tea Stall', 780, 0, 0),
    ];
    for (final (int i, (String name, int gave, int ago, int paid))
        in people.indexed) {
      final int id = await CustomerRepository.instance.insertCustomer(
        Customer(
          name: name,
          phone: '+92300000000$i',
          createdAt: now.subtract(Duration(days: ago + 40)),
        ),
      );
      await LedgerRepository.instance.addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.creditGiven,
          amountPaisa: gave * 100,
          createdAt: now.subtract(Duration(days: ago, minutes: 30)),
          items: i == 0
              ? const [
                  EntryItem(text: 'Rice 25 kg', pricePaisa: 850000),
                  EntryItem(text: 'Cooking oil 16 l', pricePaisa: 1000000),
                ]
              : const [],
        ),
        promise: i == 1
            ? PaymentPromise(
                customerId: id,
                amountPaisa: 120000,
                promisedAt: now.add(const Duration(days: 2)),
                createdAt: now,
              )
            : null,
      );
      if (paid > 0) {
        await LedgerRepository.instance.addEntry(
          LedgerEntry(
            customerId: id,
            type: EntryType.paymentReceived,
            amountPaisa: paid * 100,
            createdAt: now.subtract(Duration(days: ago ~/ 2, minutes: 5)),
          ),
        );
      }
      if (i == 0) first = (await CustomerRepository.instance.getCustomer(id))!;
    }
    final SettingsController settings = SettingsController.instance;
    await settings.load();
    await settings.update(
      settings.settings.copyWith(
        shopName: 'Demo Store',
        hideAmountsByDefault: false,
      ),
    );
  });

  tearDownAll(() async {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows still holds the file: the system cleans its temp folder.
    }
  });

  Future<void> letLoad(WidgetTester tester) async {
    // The database lives on the real clock, the screens on the test clock.
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);
    debugDisableShadows = false;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.forDark(false),
        home: screen,
      ),
    );
    await tester.runAsync(GoogleFonts.pendingFonts);
    await letLoad(tester);
  }

  Future<void> save(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../play_store/screenshots/$name.png'),
    );
    debugDisableShadows = true;
    // Close the screens, so their work ends before the next picture.
    await tester.pumpWidget(const SizedBox());
    await letLoad(tester);
  }

  testWidgets('1 home', (tester) async {
    await shot(tester, const AppShell());
    await save(tester, '1_home');
  });
  testWidgets('2 customer', (tester) async {
    await shot(tester, CustomerDetailScreen(customer: first));
    await save(tester, '2_customer');
  });
  testWidgets('3 udhaar', (tester) async {
    await shot(
      tester,
      EntryFormScreen(customer: first, type: EntryType.creditGiven),
    );
    await tester.enterText(find.byType(TextFormField).first, '1250');
    await letLoad(tester);
    await save(tester, '3_add_udhaar');
  });
  for (final (int n, String tab) in [
    (4, 'Customers'),
    (5, 'Reminders'),
    (6, 'Analytics'),
  ]) {
    testWidgets('$n $tab', (tester) async {
      await shot(tester, const AppShell());
      await tester.tap(find.text(tab).last);
      await letLoad(tester);
      await save(tester, '${n}_${tab.toLowerCase()}');
    });
  }
}
