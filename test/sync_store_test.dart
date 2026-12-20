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

  test('a new customer and entry reach the other phone, with who added it',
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
  });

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
    expect(
      history[1].changes,
      contains('Amount: Rs 500 → Rs 600'),
    );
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

  test('an entry that arrives before its customer is reported missing',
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
  });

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
    final List<CloudWrite> all = await me.store.everythingForUpload('uid-me');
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
}

