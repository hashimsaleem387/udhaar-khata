import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/sync_store.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/entry_item.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/entry_history.dart';

/// Two "phones" (two database files) that sync through a pretend cloud:
/// what one phone sends is applied on the other, the way Firestore would
/// deliver it.
class _Phone {
  _Phone(this.db)
    : store = SyncStore(db),
      customers = CustomerRepository(db),
      ledger = LedgerRepository(db);

  final AppDatabase db;
  final SyncStore store;
  final CustomerRepository customers;
  final LedgerRepository ledger;

  /// Sends this phone's waiting changes. Returns them as cloud documents.
  Future<List<CloudWrite>> send() => store.drainOutbox(inShop: true);

  /// Receives documents from the other phone.
  Future<ApplyResult> receive(List<CloudWrite> writes) => store.applyBatch(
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
        if (w.collection == CloudCollections.entryVersions) (w.id, w.data),
    ],
  );
}

void main() {
  late Directory tempDir;
  late _Phone me;
  late _Phone bhai;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('udhaar_sync_');
    AppDatabase open(String name) => AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: join(tempDir.path, name),
    );
    me = _Phone(open('me.db'));
    bhai = _Phone(open('bhai.db'));
    await me.store.setActor('uid-me');
    await bhai.store.setActor('uid-bhai');
  });

  tearDown(() async {
    await me.db.close();
    await bhai.db.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<Customer> addCustomer(_Phone phone, String name) async {
    final int id = await phone.customers.insertCustomer(
      Customer(name: name, createdAt: DateTime(2026, 12, 1)),
    );
    return (await phone.customers.getCustomer(id))!;
  }

  test(
    'a new customer and entry reach the other phone, with who added it',
    () async {
      final Customer zahid = await addCustomer(me, 'Zahid');
      expect(zahid.uid, isNotNull);
      expect(zahid.createdBy, 'uid-me');
      await me.ledger.addEntry(
        LedgerEntry(
          customerId: zahid.id!,
          type: EntryType.creditGiven,
          amountPaisa: 50000,
          createdAt: DateTime(2026, 12, 21, 19, 1),
          items: const [
            EntryItem(text: 'Ghee 2kg', pricePaisa: 30000),
            EntryItem(text: 'Eggs 12', pricePaisa: 20000),
          ],
        ),
      );

      final ApplyResult result = await bhai.receive(await me.send());
      expect(result.missingCustomers, isEmpty);

      final List<Customer> list = await bhai.customers.getCustomers();
      expect(list.single.name, 'Zahid');
      expect(list.single.uid, zahid.uid);
      expect(list.single.balancePaisa, 50000);
      final LedgerEntry entry = (await bhai.ledger.getEntries(
        list.single.id!,
      )).single;
      expect(entry.createdBy, 'uid-me');
      expect(entry.items.length, 2);
      expect(entry.items.first.text, 'Ghee 2kg');

      // Nothing comes back: applying the other phone's change is not a
      // change of this phone (no echo).
      expect(await bhai.send(), isEmpty);
    },
  );

  test('offline edits on both phones never overwrite each other', () async {
    final Customer zahid = await addCustomer(me, 'Zahid');
    await me.ledger.addEntry(
      LedgerEntry(
        customerId: zahid.id!,
        type: EntryType.creditGiven,
        amountPaisa: 50000,
        createdAt: DateTime(2026, 12, 21, 19, 1),
      ),
    );
    await bhai.receive(await me.send());

    // Both phones are offline and change the same entry.
    final LedgerEntry mine = (await me.ledger.getEntries(zahid.id!)).single;
    await me.ledger.editEntry(
      mine.copyWith(amountPaisa: 60000),
      reason: 'Forgot the sugar',
    );
    final List<CloudWrite> fromMe = await me.send();

    await Future<void>.delayed(const Duration(milliseconds: 20));
    final int bhaiCustomer = (await bhai.customers.getCustomers()).single.id!;
    final LedgerEntry theirs = (await bhai.ledger.getEntries(
      bhaiCustomer,
    )).single;
    await bhai.ledger.editEntry(
      theirs.copyWith(note: () => 'Atta 10kg'),
      reason: 'Added note',
    );
    final List<CloudWrite> fromBhai = await bhai.send();

    // Internet is back: both receive the other's version.
    await bhai.receive(fromMe);
    await me.receive(fromBhai);

    // Both phones now show the SAME entry: the later edit wins...
    final LedgerEntry a = (await me.ledger.getEntries(zahid.id!)).single;
    final LedgerEntry b = (await bhai.ledger.getEntries(bhaiCustomer)).single;
    expect(a.amountPaisa, b.amountPaisa);
    expect(a.note, b.note);
    expect(b.note, 'Atta 10kg');

    // ...and nothing is lost: both edits are in the history.
    final history = describeHistory(await me.store.history(a.uid!));
    expect(history.map((s) => s.action), ['Added', 'Edited', 'Edited']);
    expect(history[1].changes, contains('Amount: Rs 500 → Rs 600'));
    expect(history[1].version.authorUid, 'uid-me');
    expect(history[2].version.authorUid, 'uid-bhai');
  });

  test('a delete is a new version, and the balance follows it', () async {
    final Customer zahid = await addCustomer(me, 'Zahid');
    await me.ledger.addEntry(
      LedgerEntry(
        customerId: zahid.id!,
        type: EntryType.creditGiven,
        amountPaisa: 50000,
        createdAt: DateTime(2026, 12, 21, 19, 1),
      ),
    );
    await bhai.receive(await me.send());
    final LedgerEntry entry = (await me.ledger.getEntries(zahid.id!)).single;
    await me.ledger.deleteEntry(entry, reason: 'Typed twice');
    await bhai.receive(await me.send());

    final Customer onBhai = (await bhai.customers.getCustomers()).single;
    expect(onBhai.balancePaisa, 0);
    final history = describeHistory(await bhai.store.history(entry.uid!));
    expect(history.map((s) => s.action), ['Added', 'Deleted']);
  });

  test(
    'an entry that arrives before its customer is reported missing',
    () async {
      final Customer zahid = await addCustomer(me, 'Zahid');
      await me.ledger.addEntry(
        LedgerEntry(
          customerId: zahid.id!,
          type: EntryType.paymentReceived,
          amountPaisa: 10000,
          createdAt: DateTime(2026, 12, 21, 19, 1),
        ),
      );
      final List<CloudWrite> writes = await me.send();
      final ApplyResult first = await bhai.receive([
        for (final w in writes)
          if (w.collection == CloudCollections.entryVersions) w,
      ]);
      expect(first.missingCustomers, {zahid.uid});

      // Once the customer is there, the same documents apply fine.
      final ApplyResult second = await bhai.receive(writes);
      expect(second.missingCustomers, isEmpty);
      expect((await bhai.customers.getCustomers()).single.balancePaisa, -10000);
    },
  );

  test('first upload sends everything, stamped with my name', () async {
    await me.store.setActor(null); // used the app before signing in
    final Customer zahid = await addCustomer(me, 'Zahid');
    await me.ledger.addEntry(
      LedgerEntry(
        customerId: zahid.id!,
        type: EntryType.creditGiven,
        amountPaisa: 50000,
        createdAt: DateTime(2026, 12, 21, 19, 1),
      ),
    );
    final List<CloudWrite> all = await me.store.unsentWrites('uid-me');
    expect(
      all.where((w) => w.collection == CloudCollections.customers).length,
      1,
    );
    expect(
      all.where((w) => w.collection == CloudCollections.entryVersions).length,
      1,
    );
    await bhai.receive(all);
    final Customer onBhai = (await bhai.customers.getCustomers()).single;
    expect(onBhai.createdBy, 'uid-me');
    expect(onBhai.balancePaisa, 50000);
  });

  // ------------------------------------------------ safe first upload

  /// Adds a customer with [n] entries of Rs 100 each (credit).
  Future<Customer> customerWithEntries(_Phone phone, String name, int n) async {
    final Customer c = await addCustomer(phone, name);
    for (int i = 0; i < n; i++) {
      await phone.ledger.addEntry(
        LedgerEntry(
          customerId: c.id!,
          type: EntryType.creditGiven,
          amountPaisa: 10000,
          createdAt: DateTime(2026, 12, 21, 9, i),
        ),
      );
    }
    return c;
  }

  test('nothing counts as sent until the cloud confirms it', () async {
    await customerWithEntries(me, 'Zahid', 3);
    final List<CloudWrite> first = await me.store.unsentWrites('uid-me');
    expect(first.length, 4); // 1 customer + 3 entries
    // The app was closed before the cloud answered: all is sent again.
    final List<CloudWrite> again = await me.store.unsentWrites('uid-me');
    expect(again.map((w) => w.id), first.map((w) => w.id));
  });

  test(
    'an upload cut off half-way continues, with no duplicates or loss',
    () async {
      await customerWithEntries(me, 'Zahid', 4);
      await customerWithEntries(me, 'Bilal', 2);
      final cloud = _Cloud();

      // First try: everything is handed over, but only 3 entries and no
      // customer were confirmed before the phone died.
      final List<CloudWrite> first = await me.store.unsentWrites('uid-me');
      final versions = first
          .where((w) => w.collection == CloudCollections.entryVersions)
          .toList();
      cloud.send(first.take(5).toList()); // customers come first
      await me.store.markUploaded(versions.take(3).map((w) => w.id));

      // Next start: the rest (and anything unconfirmed) is sent again.
      final List<CloudWrite> second = await me.store.unsentWrites('uid-me');
      expect(
        second.where((w) => w.collection == CloudCollections.entryVersions),
        hasLength(3),
      );
      expect(cloud.send(second), isEmpty, reason: 'nothing refused');

      // The cloud has every entry exactly once...
      expect(cloud.ids(CloudCollections.entryVersions), hasLength(6));
      expect(cloud.ids(CloudCollections.customers), hasLength(2));
      // ...and a new phone that downloads it gets the same totals.
      await bhai.receive(cloud.all());
      expect(await _totalOf(bhai), await _totalOf(me));
      expect(await _totalOf(bhai), 60000);
    },
  );

  test('confirmed changes are not sent again; a new edit is', () async {
    final Customer zahid = await customerWithEntries(me, 'Zahid', 1);
    final List<CloudWrite> first = await me.store.unsentWrites('uid-me');
    await me.store.markUploaded([
      for (final w in first)
        if (w.collection == CloudCollections.entryVersions) w.id,
    ]);
    await me.store.confirmUpTo(_newestUpdatedAt(first));
    expect(await me.store.unsentWrites('uid-me'), isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    final Customer fresh = (await me.customers.getCustomer(zahid.id!))!;
    await me.customers.updateCustomer(fresh.copyWith(name: 'Zahid Bhai'));
    final List<CloudWrite> next = await me.store.unsentWrites('uid-me');
    expect(next.single.collection, CloudCollections.customers);
    expect(next.single.data['name'], 'Zahid Bhai');
  });

  test("the brother's changes are never sent back from my phone", () async {
    await customerWithEntries(me, 'Zahid', 2);
    await bhai.receive(await me.store.unsentWrites('uid-me'));
    expect(await bhai.store.unsentWrites('uid-bhai'), isEmpty);
  });

  test('a backup is saved before the first upload, only once', () async {
    await customerWithEntries(me, 'Zahid', 1);
    expect(await me.store.firstUploadBackupAt(), isNull);
    await me.store.backupBeforeFirstUpload('{"first": true}');
    expect(await me.store.firstUploadBackupAt(), isNotNull);
    expect(
      File(join(tempDir.path, SyncStore.backupDbName)).existsSync(),
      isTrue,
    );
    expect(
      String.fromCharCodes((await me.store.firstUploadBackup())!),
      '{"first": true}',
    );
    // A later upload never overwrites the first backup.
    await me.store.backupBeforeFirstUpload('{"second": true}');
    expect(
      String.fromCharCodes((await me.store.firstUploadBackup())!),
      '{"first": true}',
    );
  });

  // ------------------------------------------- two phones, both offline

  test(
    'both add entries offline, reconnect: same entries, same totals',
    () async {
      final cloud = _Cloud();
      // A shared customer, made by me while online.
      final Customer shared = await customerWithEntries(me, 'Zahid', 1);
      cloud.send(await me.send());
      await bhai.receive(cloud.all());
      final int sharedOnBhai = (await bhai.customers.getCustomers()).single.id!;

      // Both offline. I add a customer and entries; my brother adds
      // entries to the shared customer and a customer of his own.
      await customerWithEntries(me, 'Asif', 2);
      await me.ledger.addEntry(
        LedgerEntry(
          customerId: shared.id!,
          type: EntryType.paymentReceived,
          amountPaisa: 5000,
          createdAt: DateTime(2026, 12, 22, 10),
        ),
      );
      await bhai.ledger.addEntry(
        LedgerEntry(
          customerId: sharedOnBhai,
          type: EntryType.creditGiven,
          amountPaisa: 25000,
          createdAt: DateTime(2026, 12, 22, 10, 30),
        ),
      );
      await customerWithEntries(bhai, 'Bilal', 3);
      final List<CloudWrite> mine = await me.send();
      final List<CloudWrite> his = await bhai.send();

      // Back online (his phone first this time).
      expect(cloud.send(his), isEmpty);
      expect(cloud.send(mine), isEmpty);
      await me.receive(cloud.all());
      await bhai.receive(cloud.all());

      // Same customers, same entries, same totals on both phones.
      expect(await _namesOf(me), await _namesOf(bhai));
      expect(await _namesOf(me), ['Asif', 'Bilal', 'Zahid']);
      expect(await _entryUidsOf(me), await _entryUidsOf(bhai));
      expect(await _entryUidsOf(me), hasLength(1 + 2 + 1 + 1 + 3));
      expect(await _totalOf(me), await _totalOf(bhai));
      expect(await _totalOf(me), 10000 + 20000 - 5000 + 25000 + 30000);
      // Nothing duplicated in the cloud either.
      expect(cloud.ids(CloudCollections.entryVersions), hasLength(8));
    },
  );

  test(
    'both edit the same customer offline: the later edit wins everywhere',
    () async {
      final cloud = _Cloud();
      final Customer zahid = await customerWithEntries(me, 'Zahid', 1);
      cloud.send(await me.send());
      await bhai.receive(cloud.all());
      final Customer onBhai = (await bhai.customers.getCustomers()).single;

      // My brother edits first, I edit a moment later.
      await bhai.customers.updateCustomer(
        onBhai.copyWith(name: 'Zahid Bhai', phone: () => '03001111111'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final Customer mineNow = (await me.customers.getCustomer(zahid.id!))!;
      await me.customers.updateCustomer(
        mineNow.copyWith(name: 'Zahid Kiryana'),
      );
      final List<CloudWrite> mine = await me.send();
      final List<CloudWrite> his = await bhai.send();

      // My (newer) edit reaches the cloud first; his older one arrives
      // later and is refused, like the real rules do.
      expect(cloud.send(mine), isEmpty);
      expect(cloud.send(his).single.collection, CloudCollections.customers);
      await me.receive(cloud.all());
      await bhai.receive(cloud.all());

      expect(await _namesOf(me), ['Zahid Kiryana']);
      expect(await _namesOf(bhai), ['Zahid Kiryana']);
      expect(
        cloud.docs[CloudCollections.customers]!.values.single['name'],
        'Zahid Kiryana',
      );
      // Who changed it last is shown the same on both phones.
      expect((await me.customers.getCustomers()).single.updatedBy, 'uid-me');
      expect((await bhai.customers.getCustomers()).single.updatedBy, 'uid-me');
    },
  );

  test(
    'both edit the same entry offline: same result, both in the history',
    () async {
      final cloud = _Cloud();
      final Customer zahid = await customerWithEntries(me, 'Zahid', 1);
      cloud.send(await me.send());
      await bhai.receive(cloud.all());
      final int onBhai = (await bhai.customers.getCustomers()).single.id!;

      final LedgerEntry theirs = (await bhai.ledger.getEntries(onBhai)).single;
      await bhai.ledger.editEntry(
        theirs.copyWith(amountPaisa: 12000),
        reason: 'x',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final LedgerEntry ours = (await me.ledger.getEntries(zahid.id!)).single;
      await me.ledger.editEntry(ours.copyWith(amountPaisa: 15000), reason: 'y');

      cloud.send(await me.send());
      cloud.send(await bhai.send());
      await me.receive(cloud.all());
      await bhai.receive(cloud.all());

      expect(await _totalOf(me), 15000);
      expect(await _totalOf(bhai), 15000);
      final history = await me.store.history(ours.uid!);
      expect(history.map((v) => v.authorUid).toSet(), {'uid-me', 'uid-bhai'});
      expect(history, hasLength(3));
      expect((await bhai.store.history(ours.uid!)), hasLength(3));
    },
  );

  test(
    'a whole day in airplane mode: nothing lost, all sent once later',
    () async {
      // Offline: a customer with a name only, udhaar, a payment, an edit
      // and a delete. Every save works without any internet.
      final int id = await me.customers.insertCustomer(
        Customer(name: 'Name only', createdAt: DateTime(2026, 12, 22)),
      );
      await me.ledger.addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.creditGiven,
          amountPaisa: 80000,
          createdAt: DateTime(2026, 12, 22, 9),
        ),
      );
      await me.send(); // the app does this 0.3 s after each save
      await me.ledger.addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.paymentReceived,
          amountPaisa: 30000,
          createdAt: DateTime(2026, 12, 22, 10),
        ),
      );
      await me.send(); // the app does this 0.3 s after each save
      final List<LedgerEntry> entries = await me.ledger.getEntries(id);
      final LedgerEntry udhaar = entries.firstWhere(
        (e) => e.type == EntryType.creditGiven,
      );
      await me.ledger.editEntry(
        udhaar.copyWith(amountPaisa: 90000),
        reason: 'x',
      );
      await me.send(); // the app does this 0.3 s after each save
      await me.ledger.addEntry(
        LedgerEntry(
          customerId: id,
          type: EntryType.creditGiven,
          amountPaisa: 5000,
          createdAt: DateTime(2026, 12, 22, 11),
        ),
      );
      await me.send(); // the app does this 0.3 s after each save
      final LedgerEntry typo = (await me.ledger.getEntries(
        id,
      )).firstWhere((e) => e.amountPaisa == 5000);
      await me.ledger.deleteEntry(typo, reason: 'typed twice');
      await me.send(); // turns the changes into history (no internet)
      expect(await me.store.unsentCount('uid-me'), greaterThan(0));

      // The app is closed and opened again.
      final String path = join(tempDir.path, 'me.db');
      await me.db.close();
      me = _Phone(
        AppDatabase(factoryOverride: databaseFactoryFfi, pathOverride: path),
      );
      final Customer back = (await me.customers.getCustomers()).single;
      expect(back.name, 'Name only');
      expect(back.phone, isNull);
      expect(back.balancePaisa, 90000 - 30000);
      final int waiting = await me.store.unsentCount('uid-me');
      expect(waiting, greaterThan(0));

      // Internet is back: everything is sent once and confirmed.
      final cloud = _Cloud();
      final List<CloudWrite> writes = await me.store.unsentWrites('uid-me');
      expect(cloud.send(writes), isEmpty);
      await me.store.markUploaded([
        for (final w in writes)
          if (w.collection == CloudCollections.entryVersions) w.id,
      ]);
      await me.store.confirmUpTo(_newestUpdatedAt(writes));
      expect(await me.store.unsentCount('uid-me'), 0);
      expect(await me.store.unsentWrites('uid-me'), isEmpty);

      // The brother's phone gets the same khata.
      await bhai.receive(cloud.all());
      expect(await _totalOf(bhai), 60000);
      expect(cloud.ids(CloudCollections.customers), hasLength(1));
      // 3 entries, 5 versions (added x3, edited, deleted): each sent once.
      expect(cloud.ids(CloudCollections.entryVersions), hasLength(5));
    },
  );
}

/// A pretend Firestore that behaves like the real one with our rules:
/// documents keyed by id (so sending twice never duplicates), a customer
/// or promise edit OLDER than the one in the cloud is refused, and an
/// entry version can never be changed.
class _Cloud {
  final Map<String, Map<String, Map<String, Object?>>> docs = {};

  /// Sends writes; returns the ones the cloud refused.
  List<CloudWrite> send(List<CloudWrite> writes) {
    final List<CloudWrite> refused = [];
    for (final CloudWrite w in writes) {
      final Map<String, Map<String, Object?>> col = docs.putIfAbsent(
        w.collection,
        () => {},
      );
      final Map<String, Object?>? old = col[w.id];
      if (old != null && w.collection == CloudCollections.entryVersions) {
        expect(
          jsonEncode(old),
          jsonEncode(w.data),
          reason: 'history can never change',
        );
        continue;
      }
      if (old != null &&
          '${w.data['updated_at'] ?? ''}'.compareTo(
                '${old['updated_at'] ?? ''}',
              ) <
              0) {
        refused.add(w);
        continue;
      }
      col[w.id] = w.merge && old != null ? {...old, ...w.data} : {...w.data};
    }
    return refused;
  }

  Set<String> ids(String collection) => (docs[collection] ?? {}).keys.toSet();

  /// Everything in the cloud, as a new phone would download it.
  List<CloudWrite> all() => [
    for (final MapEntry<String, Map<String, Map<String, Object?>>> col
        in docs.entries)
      for (final MapEntry<String, Map<String, Object?>> doc
          in col.value.entries)
        CloudWrite(col.key, doc.key, doc.value),
  ];
}

String _newestUpdatedAt(List<CloudWrite> writes) => writes
    .map((w) => '${w.data['updated_at'] ?? ''}')
    .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);

Future<int> _totalOf(_Phone phone) async {
  int total = 0;
  for (final Customer c in await phone.customers.getCustomers()) {
    total += c.balancePaisa;
  }
  return total;
}

Future<List<String>> _namesOf(_Phone phone) async =>
    [for (final c in await phone.customers.getCustomers()) c.name]..sort();

Future<List<String>> _entryUidsOf(_Phone phone) async {
  final List<String> uids = [];
  for (final Customer c in await phone.customers.getCustomers()) {
    for (final LedgerEntry e in await phone.ledger.getEntries(c.id!)) {
      uids.add(e.uid!);
    }
  }
  return uids..sort();
}
