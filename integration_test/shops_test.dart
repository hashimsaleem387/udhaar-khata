import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:udhaar_khata/core/config/app_config.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/backup_repository.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/khata_merge.dart';
import 'package:udhaar_khata/data/khata_registry.dart';
import 'package:udhaar_khata/data/ledger_repository.dart';
import 'package:udhaar_khata/data/schema.dart';
import 'package:udhaar_khata/main.dart' as app;
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/shop_info.dart';
import 'package:udhaar_khata/services/backup_format.dart';
import 'package:udhaar_khata/services/khata_mover.dart';
import 'package:udhaar_khata/services/settings_controller.dart';
import 'package:udhaar_khata/services/sync/shop_sync.dart';

/// Accounts and shops, end to end, with made-up people and customers.
///
/// ONLY with the LOCAL Firebase emulators, and ONLY as the separate test
/// app (UDHAAR_E2E=1), because the test app is removed afterwards. See
/// tool/e2e.sh, which sets both.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final ShopSync sync = ShopSync.instance;
  const String project = 'udhaar-khata-22658';

  Future<KhataTotals> openKhata() async =>
      khataTotals(await AppDatabase.instance.database);

  Future<void> addCustomer(String name, List<int> rupees) async {
    final int id = await CustomerRepository.instance.insertCustomer(
      Customer(name: name, createdAt: DateTime.now()),
    );
    for (final int r in rupees) {
      await LedgerRepository.instance.addEntry(
        LedgerEntry(
          customerId: id,
          type: r > 0 ? EntryType.creditGiven : EntryType.paymentReceived,
          amountPaisa: r.abs() * 100,
          createdAt: DateTime.now(),
        ),
      );
    }
  }

  /// Signs in like Google would, but with a made-up test person.
  Future<void> signIn(String who) => sync.signIn((_) async {
    await FirebaseAuth.instance.signInWithCredential(
      GoogleAuthProvider.credential(
        idToken: jsonEncode({
          'sub': who,
          'email': '$who@example.com',
          'email_verified': true,
          'name': 'Test $who',
        }),
      ),
    );
    return true;
  });

  /// What ANOTHER phone does (the owner's), straight in the emulator.
  Future<void> cloud(
    String method,
    String path, [
    Map<String, Object?>? fields,
  ]) async {
    final HttpClient client = HttpClient();
    final String mask = [
      for (final String f in fields?.keys ?? const <String>[])
        'updateMask.fieldPaths=$f',
    ].join('&');
    final HttpClientRequest request = await client.openUrl(
      method,
      Uri.parse(
        'http://${AppConfig.firebaseEmulator}:8080/v1/projects/$project/'
        'databases/(default)/documents/$path?$mask',
      ),
    );
    request.headers.set('Authorization', 'Bearer owner');
    if (fields != null) {
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'fields': {
            for (final e in fields.entries) e.key: {'stringValue': e.value},
          },
        }),
      );
    }
    final HttpClientResponse response = await request.close();
    final String body = await response.transform(utf8.decoder).join();
    client.close();
    expect(response.statusCode, 200, reason: body);
  }

  Future<void> waitFor(
    WidgetTester tester,
    String what,
    bool Function() ready, {
    int seconds = 40,
  }) async {
    final DateTime end = DateTime.now().add(Duration(seconds: seconds));
    while (!ready()) {
      if (DateTime.now().isAfter(end)) {
        final Iterable<String?> texts = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data);
        fail(
          'Waited too long for: $what. Status ${sync.status}, waiting '
          '${sync.waitingCount}, error ${sync.lastError}. On screen: $texts',
        );
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 400));
    debugPrint('STEP ok: $what');
  }

  bool shown(String text) => find.textContaining(text).evaluate().isNotEmpty;

  Future<void> tap(WidgetTester tester, String text) async {
    final Finder target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> synced(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await waitFor(
      tester,
      'everything uploaded',
      () => sync.waitingCount == 0 && sync.status == SyncStatus.synced,
    );
  }

  testWidgets(
    'accounts, shops, moving, restoring, staff',
    (tester) async {
      final ErrorWidgetBuilder errorPart = ErrorWidget.builder;
      // Never against the real project.
      expect(
        AppConfig.firebaseEmulator,
        anyOf('127.0.0.1', '10.0.2.2'),
        reason: 'local emulators only',
      );
      // Never inside the real app: this test writes and deletes khatas.
      expect(
        await _processName(),
        contains('.e2e'),
        reason: 'run it with tool/e2e.sh',
      );

      // ---- A phone with a khata from before shops existed ----
      for (int i = 1; i <= 25; i++) {
        await addCustomer('Sample $i', [100 * i, 50, -20]);
      }
      const KhataTotals old = KhataTotals(
        customers: 25,
        entries: 75,
        balancePaisa: (100 * 325 + 25 * 30) * 100,
      );
      expect(await openKhata(), old);

      await app.main();
      await waitFor(tester, 'old khata opens without signing in', () {
        return shown('Kohasar Mart') && sync.isStarted;
      });
      expect(sync.isReady, isTrue);
      expect(sync.inShop, isFalse);
      // A backup like the one in Google Drive.
      final String driveFile = await BackupRepository.instance.exportJson();

      // ---- Sign up and create a shop ----
      await signIn('owner');
      expect(sync.shops, isEmpty);
      expect(await openKhata(), old, reason: 'signing in changes nothing');
      await tap(tester, 'Settings');
      await tap(tester, 'My shops');
      await tap(tester, 'Create my shop');
      await tester.enterText(find.byKey(const Key('shop-name')), 'Shop One');
      await tester.enterText(find.byKey(const Key('shop-owner')), 'Test Owner');
      await tester.enterText(
        find.byKey(const Key('shop-phone')),
        '03001234567',
      );
      await tester.enterText(find.byKey(const Key('shop-city')), 'Lahore');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(seconds: 1));
      await tap(tester, 'Create shop');
      await waitFor(
        tester,
        'asks before moving',
        () => shown('Move this khata into your new shop?') && shown('75'),
      );
      expect(await openKhata(), KhataTotals.zero, reason: 'nothing moved yet');
      await tap(tester, 'Yes, move it');
      await waitFor(tester, 'moved', () => shown('Your khata is in the shop'));
      await waitFor(
        tester,
        'cloud numbers match',
        () => shown('Everything is in the cloud, and the numbers match.'),
      );
      expect(await KhataMover.lastBackup(), isNotNull);
      await tap(tester, 'Open my khata');
      await waitFor(tester, 'the shop is open', () => shown('Shop One'));
      expect(await openKhata(), old);
      expect(sync.isOwner, isTrue);
      final ShopInfo one = sync.shop!;
      // The old file is still there, untouched.
      final AppDatabase kept = AppDatabase.file(KhataRegistry.firstLocalFile);
      expect(await khataTotals(await kept.database), old);
      await kept.close();

      // ---- Restore the old backup file, twice ----
      for (int i = 0; i < 2; i++) {
        final KhataMergeResult r = await sync.addKhata(
          KhataSource(
            decodeBackup(driveFile, currentSchemaVersion: schemaVersion),
          ),
        );
        expect(r.newCustomers + r.newEntries, 0);
        expect(r.shop, old);
      }
      await synced(tester);

      // ---- A second shop: guide, and no mixing ----
      await sync.createShop(
        const ShopInfo(id: '', name: 'Shop Two', ownerName: 'Test Owner'),
      );
      await waitFor(tester, 'guide', () => shown('Add the first customer'));
      await addCustomer('Only in two', [500]);
      await sync.closeGuideIfUsed();
      await waitFor(tester, 'second shop opens', () => shown('Shop Two'));
      final ShopInfo two = sync.shop!;
      expect((await openKhata()).customers, 1);
      await synced(tester);

      // ---- No internet: the app keeps working, and syncs later ----
      final FirebaseFirestore cloudDb = FirebaseFirestore.instance;
      await cloudDb.disableNetwork();
      await addCustomer('Made offline', [300]);
      final int offlineId =
          (await (await AppDatabase.instance.database).query(
                'customers',
                where: 'name = ?',
                whereArgs: ['Made offline'],
              )).single['id']!
              as int;
      final LedgerEntry made = (await LedgerRepository.instance.getEntries(
        offlineId,
      )).single;
      await LedgerRepository.instance.editEntry(
        made.copyWith(amountPaisa: 35000),
        reason: 'typing mistake',
      );
      final KhataTotals offline = await openKhata();
      expect(offline.customers, 2, reason: 'saved at once, offline');
      expect(offline.balancePaisa, 85000);
      await waitFor(tester, 'changes wait', () => sync.waitingCount > 0);
      await tester.pump(const Duration(seconds: 2));
      expect(sync.waitingCount, greaterThan(0));
      expect(sync.statusText, contains('waiting'));
      await cloudDb.enableNetwork();
      await synced(tester);
      // Now in the cloud, saying who made and who changed it.
      const GetOptions server = GetOptions(source: Source.server);
      final shopTwo = cloudDb.collection('shops').doc(two.id);
      final customersThere = await shopTwo
          .collection('customers')
          .where('name', isEqualTo: 'Made offline')
          .get(server);
      expect(customersThere.docs.single['created_by'], two.ownerUid);
      expect(customersThere.docs.single['updated_by'], two.ownerUid);
      final versions = await shopTwo
          .collection('entryVersions')
          .where('entry_uid', isEqualTo: made.uid)
          .get(server);
      expect(versions.docs, isNotEmpty);
      for (final v in versions.docs) {
        expect(v['author_uid'], two.ownerUid);
      }
      expect(
        versions.docs.map((v) => (v['data'] as Map)['amount_paisa']),
        contains(35000),
      );
      debugPrint('STEP ok: offline changes arrived, signed');
      await sync.openShop(one);
      await waitFor(tester, 'back in shop one', () => shown('Shop One'));
      expect(await openKhata(), old);
      expect(SettingsController.instance.settings.shopName, 'Shop One');

      // ---- Sign out: the khata is closed ----
      await synced(tester);
      await sync.signOut();
      await waitFor(tester, 'signed out', () => shown('Sign in with Google'));
      expect(await openKhata(), KhataTotals.zero);

      // ---- The same person on a new phone (no khata files) ----
      final String ownerUid = one.ownerUid;
      for (final ShopInfo s in [one, two]) {
        final String? file = await KhataRegistry.instance.fileOf(
          s.id,
          ownerUid,
        );
        final AppDatabase db = AppDatabase.file(file!);
        await db.deleteFile();
      }
      await signIn('owner');
      await waitFor(
        tester,
        'both shops found',
        () => shown('Shop One') && shown('Shop Two'),
      );
      await tap(tester, 'Shop One');
      await waitFor(
        tester,
        'khata downloaded',
        () => sync.shopId == one.id && sync.isLoaded && !sync.isSwitching,
        seconds: 60,
      );
      expect(await openKhata(), old);
      await sync.signOut();

      // ---- Staff, whose phone has a khata of its own ----
      await waitFor(tester, 'signed out', () => shown('Sign in with Google'));
      await addCustomer('Staff own 1', [10]);
      await addCustomer('Staff own 2', [20]);
      final KhataTotals staffOwn = await openKhata();
      await signIn('staff');
      expect(sync.shops, isEmpty, reason: 'sees no shops of the owner');
      await sync.joinShop(one.joinCode);
      expect(sync.waitingForApproval, isTrue);
      expect(sync.inShop, isFalse);
      final String staffUid = sync.user!.uid;
      // The owner taps Allow on their own phone.
      await cloud('PATCH', 'shops/${one.id}/members/$staffUid', {
        'name': 'Staff',
        'role': 'member',
        'addedBy': ownerUid,
      });
      await cloud('PATCH', 'shops/${one.id}/joinRequests/$staffUid', {
        'status': 'approved',
      });
      await waitFor(
        tester,
        'asks about the staff phone\'s own khata',
        () => shown('This phone has its own khata'),
        seconds: 60,
      );
      expect(await openKhata(), old, reason: 'the shop did not change');
      expect(await KhataMover.phoneTotals(), staffOwn, reason: 'nor the phone');
      await tap(tester, 'Keep it separate');
      await waitFor(tester, 'staff in the shop', () => shown('Shop One'));
      expect(sync.isOwner, isFalse);
      expect(await openKhata(), old);
      await addCustomer('Added by staff', [70]);
      await synced(tester);

      // ---- The owner removes the staff member ----
      await cloud('DELETE', 'shops/${one.id}/members/$staffUid');
      await waitFor(
        tester,
        'removed staff is out',
        () => sync.shop == null && !sync.isSwitching,
      );
      expect(await openKhata(), staffOwn, reason: 'their own khata is back');
      expect(sync.shops, isEmpty);
      await sync.signOut();

      // ---- The owner deletes the shop and brings it back ----
      await signIn('owner');
      await sync.openShop(sync.shops.firstWhere((s) => s.id == one.id));
      await waitFor(
        tester,
        'the staff entry arrived',
        () => sync.isLoaded && !sync.isSwitching,
      );
      await waitFor(
        tester,
        'question about the other khata',
        () => sync.askMove,
      );
      await sync.moveAnswered(moved: false);
      for (int i = 0; i < 100 && (await openKhata()).customers < 26; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect((await openKhata()).customers, 26);
      await sync.deleteShop();
      expect(sync.shops.map((s) => s.id), [two.id]);
      expect(sync.deletedShops.map((s) => s.id), [one.id]);
      await sync.restoreShop(sync.deletedShops.single);
      await waitFor(tester, 'shop is back', () => sync.shopId == one.id);
      expect((await openKhata()).customers, 26);
      ErrorWidget.builder = errorPart; // the app set its own
      debugPrint('ALL STEPS DONE');
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

/// The running app's package name.
Future<String> _processName() async =>
    (await File('/proc/self/cmdline').readAsString()).replaceAll('\u0000', '');
