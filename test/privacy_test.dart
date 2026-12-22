import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/services/privacy_controller.dart';
import 'package:udhaar_khata/widgets/masked_amount.dart';
import 'package:udhaar_khata/widgets/masked_text.dart';
import 'package:udhaar_khata/widgets/privacy_eye_button.dart';

/// Tests for hiding amounts: the PrivacyController, the blurred
/// MaskedAmount / MaskedText, the one app bar eye, and tap-to-peek.
/// `testWidgets` gives us a fake clock: `tester.pump(10 seconds)` moves
/// time forward instantly, so auto-hide can be tested quickly.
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

  group('controller', () {
    testWidgets('hidden by default; one switch shows and hides all', (
      tester,
    ) async {
      final c = makeController(const AppSettings());
      expect(c.isRevealed('total'), isFalse);

      await c.toggleAll();
      expect(c.isRevealed('total'), isTrue);
      expect(c.isRevealed('customer:1'), isTrue);

      await c.toggleAll();
      expect(c.isRevealed('total'), isFalse);
    });

    testWidgets('hides again after the set seconds', (tester) async {
      final c = makeController(const AppSettings(autoHideSeconds: 10));
      await c.revealAll();
      await tester.pump(const Duration(seconds: 9));
      expect(c.allRevealed, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(c.allRevealed, isFalse);
    });

    testWidgets('going to the background hides everything', (tester) async {
      final c = makeController(const AppSettings());
      await c.revealAll();
      final int before = c.hideCount;
      c.onAppHidden();
      expect(c.allRevealed, isFalse);
      // Peeking amounts see this and hide too.
      expect(c.hideCount, before + 1);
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
      await c.revealAll();
      expect(await c.allowPeek(), isTrue);
      expect(authAsked, 1);

      c.onAppHidden();
      await c.allowPeek();
      expect(authAsked, 2);
      c.hideAll(); // stop the timer before the test ends
    });

    testWidgets('a failed fingerprint keeps amounts hidden', (tester) async {
      final c = makeController(
        const AppSettings(requireAuthToReveal: true),
        passAuth: false,
      );
      expect(await c.revealAll(), isFalse);
      expect(c.isRevealed('total'), isFalse);
      expect(await c.allowPeek(), isFalse);
    });
  });

  group('widgets', () {
    Future<PrivacyController> show(
      WidgetTester tester, {
      AppSettings settings = const AppSettings(),
      bool passAuth = true,
    }) async {
      final c = makeController(settings, passAuth: passAuth);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(actions: [PrivacyEyeButton(controller: c)]),
            body: Column(
              children: [
                MaskedAmount(
                  amountPaisa: 1240000,
                  id: 'total',
                  prefix: 'Owes ',
                  controller: c,
                ),
                MaskedAmount(amountPaisa: 50000, id: 'other', controller: c),
                MaskedText(
                  '3 customers owe Rs 23,400',
                  id: 'analytics',
                  controller: c,
                ),
              ],
            ),
          ),
        ),
      );
      return c;
    }

    testWidgets('hidden: a blurred pretend amount, the words still show', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('Rs 12,400'), findsNothing);
      expect(find.text('Rs 500'), findsNothing);
      // The same pretend amount for every hidden amount.
      expect(find.text(MaskedAmount.fakeAmount), findsNWidgets(3));
      expect(find.byType(HiddenAmountPill), findsNWidgets(3));
      expect(find.byType(ImageFiltered), findsNWidgets(3));
      // "Owes " and the sentence words are not hidden.
      expect(find.text('Owes '), findsOneWidget);
      expect(find.textContaining('3 customers owe'), findsOneWidget);
      // No eye next to the amounts: only the one in the app bar.
      expect(find.byType(IconButton), findsOneWidget);
    });

    testWidgets('the app bar eye shows everything, then it hides again', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.byTooltip('Show all amounts'));
      await tester.pumpAndSettle(); // let the fade finish
      expect(find.text('Owes Rs 12,400'), findsOneWidget);
      expect(find.text('Rs 500'), findsOneWidget);
      expect(find.text('3 customers owe Rs 23,400'), findsOneWidget);
      expect(find.byType(HiddenAmountPill), findsNothing);

      await tester.tap(find.byTooltip('Hide all amounts'));
      await tester.pumpAndSettle();
      expect(find.byType(HiddenAmountPill), findsNWidgets(3));
    });

    testWidgets('tap one amount: only it shows, for 3 seconds', (tester) async {
      await show(tester);
      await tester.tap(find.byType(HiddenAmountPill).first);
      await tester.pumpAndSettle();
      expect(find.text('Owes Rs 12,400'), findsOneWidget);
      // The others stay hidden.
      expect(find.text('Rs 500'), findsNothing);
      expect(find.byType(HiddenAmountPill), findsNWidgets(2));

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Owes Rs 12,400'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Owes Rs 12,400'), findsNothing);
      expect(find.byType(HiddenAmountPill), findsNWidgets(3));
    });

    testWidgets('a peek ends early when everything is hidden', (tester) async {
      final c = await show(tester);
      await tester.tap(find.byType(HiddenAmountPill).first);
      await tester.pumpAndSettle();
      expect(find.text('Owes Rs 12,400'), findsOneWidget);
      c.onAppHidden();
      await tester.pumpAndSettle();
      expect(find.text('Owes Rs 12,400'), findsNothing);
    });

    testWidgets('a failed fingerprint: tapping does not show it', (
      tester,
    ) async {
      await show(
        tester,
        settings: const AppSettings(requireAuthToReveal: true),
        passAuth: false,
      );
      await tester.tap(find.byType(HiddenAmountPill).first);
      await tester.pumpAndSettle();
      expect(find.text('Owes Rs 12,400'), findsNothing);
    });

    testWidgets('with hiding off: real amounts and no eye', (tester) async {
      await show(
        tester,
        settings: const AppSettings(hideAmountsByDefault: false),
      );
      expect(find.text('Owes Rs 12,400'), findsOneWidget);
      expect(find.byType(HiddenAmountPill), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });
  });

  test('amounts are found inside a sentence', () {
    expect(splitMoney('Promised Rs 12.50 today, owes Rs -500'), [
      (text: 'Promised ', isMoney: false),
      (text: 'Rs 12.50', isMoney: true),
      (text: ' today, owes ', isMoney: false),
      (text: 'Rs -500', isMoney: true),
    ]);
    expect(splitMoney('Top 5 hold 62% of udhaar'), [
      (text: 'Top 5 hold 62% of udhaar', isMoney: false),
    ]);
  });
}
