import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/backup_repository.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/khata_merge.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/promise_repository.dart';
import 'package:udhaar_khata/data/schema.dart';
import 'package:udhaar_khata/data/settings_repository.dart';
import 'package:udhaar_khata/data/sync_store.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/payment_promise.dart';
import 'package:udhaar_khata/services/backup_format.dart';

/// Moving a khata into a shop, and restoring a backup into a shop: the
/// numbers stay the same, and doing it twice adds nothing.
void main() {
  late Directory dir;
  late AppDatabase phone; // the khata from before shops existed
  late AppDatabase shop;
  final List<AppDatabase> open = [];

  AppDatabase db(String name) {
    final AppDatabase d = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: join(dir.path, name),
    );
    open.add(d);
    return d;
  }

  setUpAll(sqfliteFfiInit);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('udhaar_merge_');
    open.clear();
    phone = db('phone.db');
    shop = db('shop.db');
  });
  tearDown(() async {
    for (final AppDatabase d in open) {
      await d.close();
    }
    dir.deleteSync(recursive: true);
  });

  Future<int> count(AppDatabase d, String table) async => Sqflite.firstIntValue(
    await (await d.database).rawQuery('SELECT COUNT(*) FROM $table'),
  )!;

  Future<int> customer(AppDatabase d, String name) =>
      CustomerRepository(d).insertCustomer(
        Customer(
          name: name,
          createdAt: DateTime(2026, 11, 1, 9, 0, 0, name.length),
        ),
      );

  Future<int> entry(
    AppDatabase d,
    int customerId,
    int rupees, {
    EntryType type = EntryType.creditGiven,
    int day = 1,
    PaymentPromise? promise,
  }) => LedgerRepository(d).addEntry(
    LedgerEntry(
      customerId: customerId,
      type: type,
      amountPaisa: rupees * 100,
      createdAt: DateTime(2026, 12, day, 10),
    ),
    promise: promise,
  );

  /// 3 customers, 5 entries (1 more deleted, 1 edited), 1 promise.
  /// Balance: 500 + 300 - 200 + 1000 + 250 = Rs 1,850.
  Future<void> fillPhone() async {
    final int ali = await customer(phone, 'Ali');
    final int bilal = await customer(phone, 'Bilal');
    final int zahid = await customer(phone, 'Zahid Khan');
    await entry(phone, ali, 500);
    await entry(phone, ali, 300, day: 2);
    await entry(phone, ali, 200, type: EntryType.paymentReceived, day: 3);
    await entry(
      phone,
      bilal,
      1000,
      promise: PaymentPromise(
        customerId: bilal,
        amountPaisa: 100000,
        promisedAt: DateTime(2027, 6, 1),
        createdAt: DateTime(2026, 12, 1, 10),
      ),
    );
    await entry(phone, zahid, 999, day: 4);
    final LedgerRepository ledger = LedgerRepository(phone);
    LedgerEntry e = (await ledger.getEntries(zahid)).single;
    await ledger.editEntry(e.copyWith(amountPaisa: 25000), reason: 'typo');
    await entry(phone, zahid, 77, day: 5);
    e = (await ledger.getEntries(
      zahid,
    )).firstWhere((e) => e.amountPaisa == 7700);
    await ledger.deleteEntry(e, reason: 'by mistake');
    await SettingsRepository(phone).save(
      const AppSettings(shopName: 'Old name', paymentInfo: 'Easypaisa 0300'),
    );
  }

  const KhataTotals expected = KhataTotals(
    customers: 3,
    entries: 5,
    balancePaisa: 185000,
  );

  Future<BackupSummary> backupOf(AppDatabase d) async => decodeBackup(
    await BackupRepository(d).exportJson(),
    currentSchemaVersion: schemaVersion,
  );

  Future<int> cachedBalance(AppDatabase d) async => (await CustomerRepository(
    d,
  ).getCustomers()).fold<int>(0, (sum, c) => sum + c.balancePaisa);

  test('move: same customers, entries and balance, with the history', () async {
    await fillPhone();
    final KhataMergeResult r = await mergeKhata(
      shop,
      source: await KhataSource.read(phone),
      me: 'owner',
    );
    expect(r.before, expected);
    expect(r.after, expected);
    expect(r.shop, expected);
    expect(r.newCustomers, 3);
    expect(r.newEntries, 6); // the deleted one comes along too
    expect(await cachedBalance(shop), 185000);
    // The edit history came along, and is signed by the owner.
    expect(
      await count(shop, 'entry_versions'),
      await count(phone, 'entry_versions'),
    );
    expect(await count(shop, 'payment_promises'), 1);
    final linked = await (await shop.database).rawQuery(
      'SELECT 1 FROM ledger_entries e JOIN payment_promises p '
      'ON e.promise_id = p.id AND p.entry_id = e.id',
    );
    expect(linked, hasLength(1));
    // Settings came along, but not the old name.
    final AppSettings s = await SettingsRepository(shop).load();
    expect(s.paymentInfo, 'Easypaisa 0300');
    expect(s.shopName, isNot('Old name'));
    // The old khata is untouched.
    expect(await khataTotals(await phone.database), expected);
  });

  test('a restored backup never turns off the app lock', () async {
    await fillPhone(); // saved with the app lock off
    await SettingsRepository(
      shop,
    ).save(const AppSettings(appLockEnabled: true));
    await mergeKhata(
      shop,
      source: KhataSource(await backupOf(phone)),
      me: 'me',
    );
    final AppSettings s = await SettingsRepository(shop).load();
    expect(s.appLockEnabled, isTrue);
    expect(s.paymentInfo, 'Easypaisa 0300');
  });

  test('move twice: nothing is added the second time', () async {
    await fillPhone();
    Future<KhataMergeResult> move() async =>
        mergeKhata(shop, source: await KhataSource.read(phone), me: 'owner');
    await move();
    final int versions = await count(shop, 'entry_versions');
    final int reminders = await count(shop, 'reminders');
    final int templates = await count(shop, 'reminder_templates');
    final KhataMergeResult again = await move();
    expect(again.newCustomers, 0);
    expect(again.newEntries, 0);
    expect(again.shop, expected);
    expect(await count(shop, 'entry_versions'), versions);
    expect(await count(shop, 'reminders'), reminders);
    expect(await count(shop, 'reminder_templates'), templates);
    expect(await count(shop, 'payment_promises'), 1);
  });

  test('restore a backup file twice into a shop: no duplicates', () async {
    await fillPhone();
    // Through real file text, like the file in Google Drive.
    final BackupSummary file = await backupOf(phone);
    final KhataMergeResult first = await mergeKhata(
      shop,
      source: KhataSource(file),
      me: 'owner',
    );
    expect(first.after, expected);
    final int versions = await count(shop, 'entry_versions');
    final KhataMergeResult second = await mergeKhata(
      shop,
      source: KhataSource(file),
      me: 'owner',
    );
    expect(second.newCustomers + second.newEntries, 0);
    expect(second.shop, expected);
    expect(await count(shop, 'entry_versions'), versions);

    // Also when the phone was wiped in between: the same documents again.
    final AppDatabase wiped = db('wiped.db');
    await mergeKhata(wiped, source: KhataSource(file), me: 'owner');
    Future<Set<String>> ids(AppDatabase d) async => {
      for (final w in await SyncStore(d).unsentWrites('owner'))
        '${w.collection}/${w.id}',
    };
    expect(await ids(wiped), await ids(shop));
  });

  test('restoring the file after moving the same khata adds nothing', () async {
    await fillPhone();
    final BackupSummary file = await backupOf(phone);
    await mergeKhata(shop, source: await KhataSource.read(phone), me: 'owner');
    final KhataMergeResult r = await mergeKhata(
      shop,
      source: KhataSource(file),
      me: 'owner',
    );
    expect(r.newCustomers + r.newEntries + r.keptNewer, 0);
    expect(r.shop, expected);
  });

  test('an older backup without uids can also be restored twice', () async {
    await fillPhone();
    final Map<String, Object?> json =
        jsonDecode(await BackupRepository(phone).exportJson())
            as Map<String, Object?>;
    json['schemaVersion'] = 5;
    final tables = json['tables']! as Map<String, Object?>;
    for (final Object? rows in tables.values) {
      for (final Object? row in rows! as List<Object?>) {
        (row! as Map<String, Object?>)
          ..remove('uid')
          ..remove('updated_at')
          ..remove('version_uid')
          ..remove('items');
      }
    }
    final BackupSummary old = decodeBackup(
      jsonEncode(json),
      currentSchemaVersion: schemaVersion,
    );
    for (int i = 0; i < 2; i++) {
      final KhataMergeResult r = await mergeKhata(
        shop,
        source: KhataSource(old),
        me: 'owner',
      );
      expect(r.shop, expected, reason: 'time ${i + 1}');
    }
  });

  test('newer changes in the shop are never overwritten', () async {
    await fillPhone();
    final BackupSummary file = await backupOf(phone);
    await mergeKhata(shop, source: KhataSource(file), me: 'owner');
    await SyncStore(shop).setActor('owner');
    final Customer ali = (await CustomerRepository(
      shop,
    ).getCustomers()).firstWhere((c) => c.name == 'Ali');
    await CustomerRepository(
      shop,
    ).updateCustomer(ali.copyWith(name: 'Ali Raza'));
    final LedgerRepository ledger = LedgerRepository(shop);
    final LedgerEntry e = (await ledger.getEntries(
      ali.id!,
    )).firstWhere((e) => e.amountPaisa == 50000);
    await ledger.editEntry(e.copyWith(amountPaisa: 60000), reason: 'fixed');

    final KhataMergeResult r = await mergeKhata(
      shop,
      source: KhataSource(file),
      me: 'owner',
    );
    expect(r.keptNewer, 2);
    expect(r.shop.balancePaisa, 185000 + 10000);
    expect(
      (await CustomerRepository(shop).getCustomer(ali.id!))!.name,
      'Ali Raza',
    );
  });

  test('adding to a shop that has its own khata keeps both', () async {
    await fillPhone();
    final int other = await customer(shop, 'Shop customer');
    await entry(shop, other, 40);
    final KhataMergeResult r = await mergeKhata(
      shop,
      source: await KhataSource.read(phone),
      me: 'staff',
    );
    expect(r.after, expected); // the added part
    expect(r.shop.customers, 4);
    expect(r.shop.entries, 6);
    expect(r.shop.balancePaisa, 185000 + 4000);
  });

  test('numbers that do not match: nothing at all is changed', () async {
    await fillPhone();
    final BackupSummary file = await backupOf(phone);
    // Two rows that claim to be the same entry: one would get lost.
    final rows = file.tables['ledger_entries']!;
    rows[1]['uid'] = rows[0]['uid'];
    await expectLater(
      mergeKhata(shop, source: KhataSource(file), me: 'owner'),
      throwsA(isA<KhataMismatchException>()),
    );
    expect(await khataTotals(await shop.database), KhataTotals.zero);
    expect(await count(shop, 'entry_versions'), 0);
    // And the change triggers are on again.
    await customer(shop, 'New');
    expect(await count(shop, 'sync_outbox'), 1);
  });

  test('everything added is waiting to be sent, in my own name', () async {
    await fillPhone();
    await mergeKhata(shop, source: await KhataSource.read(phone), me: 'owner');
    final List<CloudWrite> writes = await SyncStore(shop).unsentWrites('owner');
    int of(String c) => writes.where((w) => w.collection == c).length;
    expect(of(CloudCollections.customers), 3);
    expect(of(CloudCollections.promises), 1);
    expect(
      of(CloudCollections.entryVersions),
      await count(shop, 'entry_versions'),
    );
    for (final CloudWrite w in writes) {
      expect(w.data['author_uid'] ?? w.data['updated_by'], 'owner');
    }
    // A new phone that downloads it all sees the same khata.
    final AppDatabase newPhone = db('new.db');
    List<(String, Map<String, Object?>)> docs(String c) => [
      for (final w in writes)
        if (w.collection == c) (w.id, w.data),
    ];
    await SyncStore(newPhone).applyBatch(
      customers: docs(CloudCollections.customers),
      promises: docs(CloudCollections.promises),
      versions: docs(CloudCollections.entryVersions),
    );
    expect(await khataTotals(await newPhone.database), expected);
  });

  test('a customer deleted in the shop comes back from a backup, on every '
      'phone', () async {
    await fillPhone();
    final BackupSummary file = await backupOf(phone);
    final AppDatabase staff = db('staff.db');
    Future<void> deliver(List<CloudWrite> writes) =>
        SyncStore(staff).applyBatch(
          customers: [
            for (final w in writes)
              if (w.collection == CloudCollections.customers) (w.id, w.data),
          ],
          promises: [
            for (final w in writes)
              if (w.collection == CloudCollections.promises) (w.id, w.data),
          ],
          versions: [
            for (final w in writes)
              if (w.collection == CloudCollections.entryVersions)
                (w.id, w.data),
          ],
        );
    final SyncStore store = SyncStore(shop);
    await store.setActor('owner');
    await mergeKhata(shop, source: KhataSource(file), me: 'owner');
    await deliver(await store.unsentWrites('owner'));

    final Customer ali = (await CustomerRepository(
      shop,
    ).getCustomers()).firstWhere((c) => c.name == 'Ali');
    await CustomerRepository(shop).deleteCustomerPermanently(ali.id!);
    await deliver(await store.drainOutbox(inShop: true));
    expect((await khataTotals(await staff.database)).customers, 2);

    final KhataMergeResult r = await mergeKhata(
      shop,
      source: KhataSource(file),
      me: 'owner',
    );
    expect(r.after, expected);
    await deliver(await store.unsentWrites('owner'));
    expect(await khataTotals(await staff.database), expected);
  });

  test('entries of a deleted customer do not block a new phone', () async {
    final SyncStore store = SyncStore(shop);
    final ApplyResult r = await store.applyBatch(
      versions: [
        (
          'v1',
          {
            'entry_uid': 'e1',
            'customer_uid': 'gone',
            'author_uid': 'owner',
            'at': '2026-12-01T10:00:00.000',
            'data': {'type': 'creditGiven', 'amount_paisa': 100},
          },
        ),
      ],
      deletedCustomers: {'gone'},
    );
    expect(r.missingCustomers, isEmpty);
    expect(await count(shop, 'ledger_entries'), 0);
    expect(await count(shop, 'entry_versions'), 1); // history is kept
  });

  test(
    'a bigger khata (300 customers) moves in a few seconds',
    () async {
      final Database d = await phone.database;
      final Batch batch = d.batch();
      for (int i = 1; i <= 300; i++) {
        final String at = DateTime(
          2026,
          1,
          1,
        ).add(Duration(minutes: i)).toIso8601String();
        batch.insert('customers', {'id': i, 'name': 'C$i', 'created_at': at});
        for (int n = 0; n < 5; n++) {
          batch.insert('ledger_entries', {
            'customer_id': i,
            'type': n == 4 ? 'paymentReceived' : 'creditGiven',
            'amount_paisa': 10000,
            'created_at': at,
          });
        }
      }
      await batch.commit(noResult: true);
      final Stopwatch clock = Stopwatch()..start();
      final KhataSource source = await KhataSource.read(phone);
      final int reading = clock.elapsedMilliseconds;
      final KhataMergeResult r = await mergeKhata(
        shop,
        source: source,
        me: 'owner',
      );
      expect(
        r.after,
        const KhataTotals(
          customers: 300,
          entries: 1500,
          balancePaisa: 300 * 30000,
        ),
      );
      expect(clock.elapsed, lessThan(const Duration(seconds: 40)));
      // ignore: avoid_print
      print('reading $reading ms, all ${clock.elapsedMilliseconds} ms');
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('promises stay pending after a move', () async {
    await fillPhone();
    await mergeKhata(shop, source: await KhataSource.read(phone), me: 'owner');
    final int id =
        (await (await shop.database).query('payment_promises')).single['id']
            as int;
    final PaymentPromise p = (await PromiseRepository(shop).getPromise(id))!;
    expect(p.status, PromiseStatus.pending);
    expect(p.amountPaisa, 100000);
  });
}
