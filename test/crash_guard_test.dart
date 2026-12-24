import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/core/utils/crash_guard.dart';
import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/screens/root_gate.dart';
import 'package:udhaar_khata/services/backup_format.dart';
import 'package:udhaar_khata/services/settings_controller.dart';
import 'package:udhaar_khata/services/sync/cloud_problem.dart';
import 'package:udhaar_khata/services/sync/shop_sync.dart';
import 'package:udhaar_khata/services/sync/sign_in_service.dart';

import 'helpers.dart';

/// Errors nobody expected, and a khata that can't be opened.
void main() {
  useTempKhata();

  testWidgets('unexpected errors: logged, a calm message, no red screen', (
    tester,
  ) async {
    final FlutterExceptionHandler? oldError = FlutterError.onError;
    final oldBackground = PlatformDispatcher.instance.onError;
    final ErrorWidgetBuilder oldPart = ErrorWidget.builder;
    final DebugPrintCallback oldPrint = debugPrint;
    final List<String> log = [];
    try {
      FlutterError.onError = (_) {}; // not a failure of this test
      debugPrint = (String? text, {int? wrapWidth}) => log.add(text ?? '');
      final GlobalKey<NavigatorState> key = GlobalKey();
      installCrashGuard(key);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: Scaffold(
            body: Column(
              children: [
                const Text('the rest still works'),
                Builder(builder: (_) => throw StateError('broken part')),
              ],
            ),
          ),
        ),
      );
      expect(find.textContaining('could not be shown'), findsOneWidget);
      expect(find.text('the rest still works'), findsOneWidget);
      expect(log.join('\n'), contains('broken part'));

      // Work nobody waited for.
      final bool handled = PlatformDispatcher.instance.onError!(
        StateError('lost work'),
        StackTrace.current,
      );
      await tester.pump();
      expect(handled, isTrue, reason: 'the app stays open');
      expect(find.textContaining('Something went wrong'), findsOneWidget);
      expect(log.join('\n'), contains('lost work'));
      await tester.pump(const Duration(seconds: 10));
    } finally {
      FlutterError.onError = oldError;
      PlatformDispatcher.instance.onError = oldBackground;
      ErrorWidget.builder = oldPart;
      debugPrint = oldPrint;
    }
  });

  testWidgets('a khata that can\'t be opened is not "no khata", and Retry '
      'opens it', (tester) async {
    final Database db = await real(tester, () => AppDatabase.instance.database);
    await tester.runAsync(
      () => db.execute('ALTER TABLE customers RENAME TO hidden'),
    );
    await tester.runAsync(ShopSync.instance.prepare);
    expect(ShopSync.instance.openProblem, isNotNull);
    await tester.pumpWidget(const MaterialApp(home: RootGate()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Your khata could not be opened'), findsOneWidget);
    expect(find.textContaining('Sign in'), findsNothing);

    await tester.runAsync(
      () => db.execute('ALTER TABLE hidden RENAME TO customers'),
    );
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Your khata could not be opened'), findsNothing);
    expect(ShopSync.instance.openProblem, isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('settings that failed to load are never overwritten', (
    tester,
  ) async {
    final SettingsController settings = SettingsController.instance;
    await tester.runAsync(settings.load);
    await tester.runAsync(
      () => settings.update(settings.settings.copyWith(shopName: 'Real Shop')),
    );
    final Database db = await real(tester, () => AppDatabase.instance.database);
    await tester.runAsync(
      () => db.execute('ALTER TABLE app_settings RENAME TO hidden'),
    );
    await tester.runAsync(settings.load);
    expect(settings.loadFailed, isTrue);
    await tester.runAsync(
      () => db.execute('ALTER TABLE hidden RENAME TO app_settings'),
    );
    Object? refused;
    await tester.runAsync(() async {
      try {
        await settings.update(const AppSettings(shopName: 'Default'));
      } catch (error) {
        refused = error;
      }
    });
    expect(refused, isNotNull);
    expect(settings.settings.shopName, 'Real Shop');
    expect(settings.loadFailed, isFalse);
  });

  test('Google refusing the app is not "the person cancelled"', () {
    const GoogleSignInException closed = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'activity is cancelled by the user.',
    );
    const GoogleSignInException refused = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: '[16] Account reauth failed.',
    );
    expect(SignInService.isGoogleCancelled(closed), isTrue);
    expect(SignInService.isGoogleCancelled(refused), isFalse);
    expect(cloudErrorText(refused, online: true), contains('not set up'));
  });

  test('a photo chosen as a backup gets a clear reason', () {
    expect(
      () => backupText([0xFF, 0xD8, 0xFF, 0xE0]),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('not a backup file'),
        ),
      ),
    );
    expect(backupText([0x7B, 0x7D]), '{}');
  });
}
