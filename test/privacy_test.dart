import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/services/privacy_controller.dart';
import 'package:udhaar_khata/widgets/masked_amount.dart';

/// Tests for hiding amounts: the PrivacyController and the MaskedAmount
/// widget. `testWidgets` gives us a fake clock: `tester.pump(10 seconds)`
/// moves time forward instantly, so auto-hide can be tested quickly.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  /// A controller with the given settings and a pretend fingerprint check
  /// that answers `passAuth` and counts how often it was asked.
  late int authAsked;
  PrivacyController makeController(
    AppSettings settings, {
    bool passAuth = true,
  }) {
    authAsked = 0;
    return PrivacyController(
      readSettings: () => settings,
      authenticate: (reason) async {
        authAsked++;
        return passAuth;
      },
    );
  }

  testWidgets('hidden by default; reveal shows only that id', (tester) async {
    final c = makeController(const AppSettings());
    expect(c.isRevealed('total'), isFalse);

    await c.reveal('total');
    expect(c.isRevealed('total'), isTrue);
    expect(c.isRevealed('customer:1'), isFalse);

    c.hide('total');
    expect(c.isRevealed('total'), isFalse);
  });

  testWidgets('auto-hides after the set seconds', (tester) async {
    final c = makeController(const AppSettings(autoHideSeconds: 10));
    await c.reveal('customer:1');

    await tester.pump(const Duration(seconds: 9));
    expect(c.isRevealed('customer:1'), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(c.isRevealed('customer:1'), isFalse);
  });

  testWidgets('show all / hide all, and toggle while all are shown', (
    tester,
  ) async {
    final c = makeController(const AppSettings());
    await c.revealAll();
    expect(c.isRevealed('anything'), isTrue);
    expect(c.allRevealed, isTrue);

    // Tapping any eye while everything shows hides everything.
    await c.toggle('customer:3');
    expect(c.allRevealed, isFalse);
    expect(c.isRevealed('customer:3'), isFalse);
  });

  testWidgets('going to the background hides everything', (tester) async {
    final c = makeController(const AppSettings());
    await c.reveal('total');
    await c.revealAll();
    c.onAppHidden();
    expect(c.isRevealed('total'), isFalse);
    expect(c.allRevealed, isFalse);
  });

  testWidgets('with "Hide amounts" off, everything always shows', (
    tester,
  ) async {
    final c = makeController(const AppSettings(hideAmountsByDefault: false));
    expect(c.enabled, isFalse);
    expect(c.isRevealed('total'), isTrue);
  });

  testWidgets('fingerprint asked once, again after the app was hidden', (
    tester,
  ) async {
    final c = makeController(const AppSettings(requireAuthToReveal: true));
    await c.reveal('total');
    await c.reveal('customer:1');
    expect(authAsked, 1);

    c.onAppHidden();
    await c.reveal('total');
    expect(authAsked, 2);
    c.hideAll(); // stop the timers before the test ends
  });

  testWidgets('a failed fingerprint keeps the amount hidden', (tester) async {
    final c = makeController(
      const AppSettings(requireAuthToReveal: true),
      passAuth: false,
    );
    expect(await c.reveal('total'), isFalse);
    expect(c.isRevealed('total'), isFalse);
  });

  group('MaskedAmount widget', () {
    Future<PrivacyController> show(
      WidgetTester tester, {
      AppSettings settings = const AppSettings(),
      bool showEye = true,
    }) async {
      final c = makeController(settings);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MaskedAmount(
              amountPaisa: 1240000,
              id: 'total',
              showEye: showEye,
              controller: c,
            ),
          ),
        ),
      );
      return c;
    }

    testWidgets('tap the eye to show, then it hides by itself', (tester) async {
      await show(tester);
      expect(find.text(MaskedAmount.hiddenText), findsOneWidget);
      expect(find.text('Rs 12,400'), findsNothing);

      await tester.tap(find.byIcon(Icons.visibility));
      await tester.pumpAndSettle(); // let the fade finish
      expect(find.text('Rs 12,400'), findsOneWidget);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

      await tester.pump(const Duration(seconds: 11)); // past auto-hide
      await tester.pumpAndSettle();
      expect(find.text(MaskedAmount.hiddenText), findsOneWidget);
    });

    testWidgets('no eye when hiding is off; the amount just shows', (
      tester,
    ) async {
      await show(
        tester,
        settings: const AppSettings(hideAmountsByDefault: false),
      );
      expect(find.text('Rs 12,400'), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('showEye false hides the button but still masks', (
      tester,
    ) async {
      await show(tester, showEye: false);
      expect(find.text(MaskedAmount.hiddenText), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
    });
  });
}
