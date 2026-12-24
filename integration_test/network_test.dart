import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:udhaar_khata/core/config/app_config.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/data/khata_registry.dart';
import 'package:udhaar_khata/main.dart' as app;
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/services/sync/shop_sync.dart';

/// Creating a shop on good, slow, dead and breaking internet, and deleting
/// an account. Only with tool/e2e.sh: local emulators, separate test app.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final ShopSync sync = ShopSync.instance;
  const String project = 'udhaar-khata-22658';

  Future<(int, String)> http(
    String method,
    String url, [
    Map<String, String> headers = const {},
  ]) async {
    final HttpClient client = HttpClient();
    final HttpClientRequest request = await client.openUrl(
      method,
      Uri.parse(url),
    );
    headers.forEach(request.headers.set);
    final HttpClientResponse response = await request.close();
    final String body = await response.transform(utf8.decoder).join();
    client.close();
    return (response.statusCode, body);
  }

  Future<void> internet(String mode) async =>
      expect((await http('GET', 'http://127.0.0.1:8091/$mode')).$2, mode);

  /// Every document of a collection, as the server itself sees it (not
  /// through the pretend connection).
  Future<List<Object?>> inCloud(String path) async {
    final (int status, String body) = await http(
      'GET',
      'http://127.0.0.1:8092/v1/projects/$project/databases/(default)/'
          'documents/$path',
      {'Authorization': 'Bearer owner'},
    );
    expect(status, 200, reason: body);
    return ((jsonDecode(body) as Map)['documents'] as List?) ?? const [];
  }

  Future<int> waitFor(
    WidgetTester tester,
    String what,
    bool Function() ready, {
    int seconds = 45,
  }) async {
    final Stopwatch watch = Stopwatch()..start();
    while (!ready()) {
      if (watch.elapsed.inSeconds > seconds) {
        final texts = tester.widgetList<Text>(find.byType(Text));
        fail('Waited too long for: $what. ${[for (final t in texts) t.data]}');
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
    debugPrint('STEP ok: $what (${watch.elapsedMilliseconds} ms)');
    return watch.elapsedMilliseconds;
  }

  bool shown(String text) => find.textContaining(text).evaluate().isNotEmpty;

  Future<void> tap(WidgetTester tester, String text) async {
    final Finder target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 100));
  }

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

  Future<void> fillForm(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(const Key('shop-name')), name);
    await tester.enterText(find.byKey(const Key('shop-owner')), 'Test Owner');
    await tester.enterText(find.byKey(const Key('shop-phone')), '03001234567');
    await tester.enterText(find.byKey(const Key('shop-city')), 'Lahore');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets(
    'shops on bad internet, and deleting the account',
    (tester) async {
      final ErrorWidgetBuilder errorPart = ErrorWidget.builder;
      expect(AppConfig.firebaseEmulator, '127.0.0.1');
      expect(
        await File('/proc/self/cmdline').readAsString(),
        contains('.e2e'),
        reason: 'never inside the real app',
      );
      await internet('good');
      await app.main();
      await waitFor(
        tester,
        'sign-in screen',
        () => shown('Sign in with Google'),
      );

      // For each kind of trouble: create, fail in time with everything still
      // typed, repair the internet, press Retry, and there is ONE shop.
      for (final (int i, String mode) in [
        'good',
        'slow',
        'dead',
        'mute',
        'cut',
      ].indexed) {
        await internet('good');
        await signIn('net_$mode');
        await waitFor(tester, 'my shops', () => shown('Create my shop'));
        await waitFor(tester, 'shops looked up', () => !sync.isFindingShops);
        await tap(tester, 'Create my shop');
        await tester.pump(const Duration(seconds: 1));
        await fillForm(tester, 'Shop $mode');

        await internet(mode);
        await tap(tester, 'Create shop');
        if (mode == 'good' || mode == 'slow') {
          final int ms = await waitFor(
            tester,
            '$mode: shop is open',
            () => sync.inShop && !sync.isSwitching,
          );
          debugPrint('NETWORK $mode internet: shop made in $ms ms');
          if (mode == 'good') expect(ms, lessThan(5000));
        } else {
          final int ms = await waitFor(
            tester,
            '$mode: says so and offers Retry',
            () => shown('Retry'),
          );
          debugPrint('NETWORK $mode internet: told after $ms ms');
          expect(ms, lessThan(40000), reason: 'no endless loading');
          // The phone's real internet works, so it must not be blamed.
          expect(shown('No internet'), isFalse);
          expect(shown('Shop $mode'), isTrue, reason: 'nothing typed is lost');
          expect(sync.inShop, isFalse);
          await internet('good');
          await tap(tester, 'Retry');
          await waitFor(
            tester,
            '$mode: Retry opens the shop',
            () => sync.inShop && !sync.isSwitching,
          );
        }
        expect(sync.shopName, 'Shop $mode');
        await internet('good');
        expect(
          await inCloud('shops'),
          hasLength(i + 1),
          reason: 'one shop each',
        );
        await tester.pump(const Duration(seconds: 1));
        await sync.signOut();
        await waitFor(tester, 'signed out', () => shown('Sign in with Google'));
      }

      // ---- Delete my account ----
      await signIn('net_good');
      await waitFor(tester, 'shop back', () => sync.inShop && sync.isLoaded);
      final String uid = sync.user!.uid;
      final String shopId = sync.shopId!;
      for (int i = 0; i < 3; i++) {
        await CustomerRepository.instance.insertCustomer(
          Customer(name: 'Sample $i', createdAt: DateTime.now()),
        );
      }
      await waitFor(tester, 'uploaded', () => sync.waitingCount == 0);
      await tester.pump(const Duration(seconds: 2));
      await waitFor(tester, 'really uploaded', () => sync.waitingCount == 0);
      expect(await inCloud('shops/$shopId/customers'), hasLength(3));

      // ---- The cloud refuses a change, and later allows it ----
      await internet('refuse');
      await CustomerRepository.instance.insertCustomer(
        Customer(name: 'Refused first', createdAt: DateTime.now()),
      );
      await waitFor(
        tester,
        'refused change is shown as a problem',
        () => sync.status == SyncStatus.error,
      );
      expect(await inCloud('shops/$shopId/customers'), hasLength(3));
      await internet('allow');
      await waitFor(
        tester,
        'sent again by itself',
        () => sync.status == SyncStatus.synced && sync.waitingCount == 0,
        seconds: 90,
      );
      expect(await inCloud('shops/$shopId/customers'), hasLength(4));
      final String? file = await KhataRegistry.instance.fileOf(shopId, uid);
      expect(file, isNotNull);

      expect(await sync.deleteAccount(confirm: () async => false), isFalse);
      expect(await inCloud('shops'), hasLength(5), reason: 'cancelled');

      expect(await sync.deleteAccount(confirm: () async => true), isTrue);
      await waitFor(tester, 'signed out', () => shown('Sign in with Google'));
      expect(await inCloud('shops'), hasLength(4), reason: 'only my own shop');
      for (final String path in ['customers', 'members', 'entryVersions']) {
        expect(await inCloud('shops/$shopId/$path'), isEmpty);
      }
      expect(await inCloud('users/$uid/shops'), isEmpty);
      expect(await KhataRegistry.instance.fileOf(shopId, uid), isNull);
      expect(sync.user, isNull);
      // The same person can start again, as someone new.
      await signIn('net_good');
      expect(sync.user!.uid, isNot(uid));
      expect(sync.shops, isEmpty);
      await sync.signOut();
      await AppDatabase.instance.close();
      ErrorWidget.builder = errorPart; // the app set its own
      debugPrint('ALL STEPS DONE');
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
