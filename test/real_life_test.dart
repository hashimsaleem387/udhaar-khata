import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/core/utils/customer_search.dart';
import 'package:udhaar_khata/core/utils/money_format.dart';
import 'package:udhaar_khata/core/utils/rupee_input.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/entry_item.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/pdf_export.dart';
import 'package:udhaar_khata/services/receipt.dart';
import 'package:udhaar_khata/services/whatsapp_service.dart';

/// Phase 7: a real day at Kohasar Mart, on a real SQLite database.
/// Rush hour, 250+ customers, big amounts, long and Urdu names, and the
/// PDF / WhatsApp with all of that.
void main() {
  late Directory tempDir;
  late AppDatabase db;
  late CustomerRepository customers;
  late LedgerRepository ledger;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('udhaar_real_');
    db = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: join(tempDir.path, 'shop.db'),
    );
    customers = CustomerRepository(db);
    ledger = LedgerRepository(db);
  });

  tearDown(() async {
    await (await db.database).close();
    tempDir.deleteSync(recursive: true);
  });

  Future<Customer> addCustomer(String name, {String? phone}) async {
    final int id = await customers.insertCustomer(
      Customer(name: name, phone: phone, createdAt: DateTime(2026, 12, 1)),
    );
    return (await customers.getCustomer(id))!;
  }

  Future<int> add(
    Customer c,
    EntryType type,
    int rupees, {
    List<EntryItem> items = const [],
    DateTime? at,
  }) => ledger.addEntry(
    LedgerEntry(
      customerId: c.id!,
      type: type,
      amountPaisa: rupees * paisaPerRupee,
      createdAt: at ?? DateTime(2026, 12, 22, 19),
      items: items,
    ),
  );

  test('rush hour: 150 quick entries in a row, every balance exact', () async {
    final List<Customer> crowd = [
      for (int i = 0; i < 30; i++) await addCustomer('Customer $i'),
    ];
    final Map<int, int> expected = {};
    final Stopwatch clock = Stopwatch()..start();
    for (int n = 0; n < 150; n++) {
      final Customer c = crowd[(n * 7) % crowd.length];
      final bool payment = n % 3 == 0;
      final int rupees = 50 + n * 13;
      await add(
        c,
        payment ? EntryType.paymentReceived : EntryType.creditGiven,
        rupees,
      );
      expected[c.id!] =
          (expected[c.id!] ?? 0) + (payment ? -rupees : rupees) * 100;
    }
    clock.stop();
    for (final Customer c in crowd) {
      final Customer saved = (await customers.getCustomer(c.id!))!;
      expect(saved.balancePaisa, expected[c.id!] ?? 0, reason: c.name);
    }
    // Each save (with its history log) is quick even on a slow computer.
    expect(clock.elapsedMilliseconds / 150, lessThan(200));
  });

  test('250 customers: search and sort stay fast', () async {
    final List<Customer> all = [
      for (int i = 0; i < 260; i++)
        Customer(
          id: i + 1,
          name: i == 137 ? 'Muhammad Abdul Rehman' : 'Customer number $i',
          phone: '+92300${(1000000 + i)}',
          createdAt: DateTime(2026),
          balancePaisa: (i * 4321) % 900000 * 100,
        ),
    ];
    final Stopwatch clock = Stopwatch()..start();
    late List<Customer> found;
    for (int i = 0; i < 20; i++) {
      found = searchAndSortCustomers(all, query: 'abdul');
    }
    clock.stop();
    expect(found.single.name, 'Muhammad Abdul Rehman');
    // 20 searches (one per typed letter) in well under a frame each.
    expect(clock.elapsedMilliseconds / 20, lessThan(16));
    final List<Customer> sorted = searchAndSortCustomers(all);
    for (int i = 1; i < sorted.length; i++) {
      expect(
        sorted[i - 1].balancePaisa,
        greaterThanOrEqualTo(sorted[i].balancePaisa),
      );
    }
  });

  test(
    'big amounts: Rs 1,25,000 and the largest allowed add up exactly',
    () async {
      final Customer c = await addCustomer('Wholesale Bhai');
      await add(c, EntryType.creditGiven, 125000);
      // The amount box takes at most 7 digits: Rs 9,999,999.
      for (int i = 0; i < 20; i++) {
        await add(c, EntryType.creditGiven, 9999999);
      }
      await add(c, EntryType.paymentReceived, 1);
      final Customer saved = (await customers.getCustomer(c.id!))!;
      const int total = 125000 + 20 * 9999999 - 1;
      expect(saved.balancePaisa, total * paisaPerRupee);
      expect(formatMoney(saved.balancePaisa), 'Rs 200,124,979');
      expect(formatMoney(125000 * paisaPerRupee), 'Rs 125,000');
    },
  );

  test('long, Urdu and emoji names are saved and found', () async {
    const List<String> names = [
      'Muhammad Abdul Rehman Qureshi (Rickshaw Wala, Gali No. 4, '
          'opposite the big masjid)',
      'محمد علی',
      'Ali 🛺 Bhai',
      "D'Souza & Sons #2",
    ];
    for (final String name in names) {
      await addCustomer(name);
    }
    final List<Customer> all = await customers.getCustomers();
    expect(all.map((c) => c.name), containsAll(names));
    expect(searchAndSortCustomers(all, query: 'محمد').single.name, 'محمد علی');
    expect(
      searchAndSortCustomers(all, query: 'rickshaw').single.name,
      names.first,
    );
  });

  test('a busy khata makes a many-page PDF, even with an Urdu name', () async {
    final Customer c = Customer(
      id: 1,
      name: 'محمد علی Kohasar',
      createdAt: DateTime(2026),
    );
    // A year of entries (made in memory: the PDF is what is tested).
    final List<LedgerEntry> entries = [
      for (int i = 0; i < 400; i++)
        LedgerEntry(
          id: i + 1,
          customerId: 1,
          type: i % 4 == 0 ? EntryType.paymentReceived : EntryType.creditGiven,
          amountPaisa: (100 + i) * paisaPerRupee,
          createdAt: DateTime(2026, 1, 1).add(Duration(hours: i * 7)),
          items: i % 10 == 1
              ? const [
                  EntryItem(text: 'Ghee 2kg', pricePaisa: 100000),
                  EntryItem(text: 'چینی 5kg', pricePaisa: 75000),
                ]
              : const [],
        ),
    ].reversed.toList(); // newest first, like the khata
    final bytes = await statementPdf(
      customer: c,
      entries: entries,
      settings: const AppSettings(),
      now: DateTime(2026, 12, 22),
    );
    // A real PDF file came out.
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(20000));
    // Urdu letters become "?" (the PDF font has no Urdu), never a crash.
    expect(pdfSafe('محمد علی'), '???? ???');
  });

  test('WhatsApp receipt with items and odd characters makes a safe link', () {
    final String message = receiptMessage(
      type: EntryType.creditGiven,
      amountPaisa: 175000 * paisaPerRupee,
      newBalancePaisa: 300000 * paisaPerRupee,
      shopName: 'Kohasar Mart',
      items: const [
        EntryItem(text: 'Ghee & Oil #1', pricePaisa: 100000 * paisaPerRupee),
        EntryItem(text: 'چینی 50kg?', pricePaisa: 75000 * paisaPerRupee),
      ],
    );
    final Uri? link = WhatsAppService.reminderLink(
      phone: '0300 1234567',
      message: message,
    );
    expect(link, isNotNull);
    // The message comes back exactly, with &, # and ? kept as text.
    expect(link!.queryParameters['text'], message);
    expect(link.toString(), isNot(contains(' ')));
    expect(message, contains('Ghee & Oil #1'));
    expect(message, contains('Rs 175,000'));
  });

  test('amount boxes: paisa are flagged, commas and long numbers are safe', () {
    String clean(String s, [int max = 9]) =>
        RupeeInputFormatter.clean(s, maxDigits: max);
    // The dot stays (so it can never become 1250); the box then says so.
    expect(clean('12.50'), '12.50');
    expect(clean('1,25,000.759'), '125000.75');
    expect(clean('1.2.3'), '1.23');
    expect(rupeeProblem('12.50'), isNotNull);
    expect(rupeeProblem('1250'), isNull);
    expect(clean('1,25,000'), '125000');
    expect(clean(' 5 000 '), '5000');
    expect(clean('-500'), '500');
    expect(clean('Rs 1,200.75'), '1200.75');
    expect(clean('99999999999999999999'), '999999999');
    expect(clean('12345678', 7), '1234567');
    expect(clean('.5'), '.5');
    // Boxes without a message keep only the whole rupees.
    expect(wholeRupees('12.50'), 12);
    expect(wholeRupees('1250'), 1250);
    expect(wholeRupees(''), isNull);
  });

  test('bad phone numbers give no WhatsApp link (nothing is sent)', () {
    for (final String bad in ['', '123', 'abcdefghijk', '0300-12']) {
      expect(
        WhatsAppService.reminderLink(phone: bad, message: 'hi'),
        isNull,
        reason: bad,
      );
    }
  });
}
