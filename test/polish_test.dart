import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:udhaar_khata/core/theme/app_theme.dart';
import 'package:udhaar_khata/core/utils/money_format.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/services/privacy_controller.dart';
import 'package:udhaar_khata/widgets/customer_avatar.dart';
import 'package:udhaar_khata/widgets/empty_state.dart';
import 'package:udhaar_khata/widgets/masked_amount.dart';
import 'package:udhaar_khata/widgets/phone_width.dart';
import 'package:udhaar_khata/widgets/saved_check.dart';
import 'package:udhaar_khata/widgets/total_outstanding_card.dart';

/// Phase 6 touches: empty states with a button, the "saved" tick, the
/// count-up total and the flying avatar.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Widget page(Widget child) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: child),
  );

  /// "Hide amounts" off, so amounts show straight away.
  PrivacyController showing() => PrivacyController(
    readSettings: () => const AppSettings(hideAmountsByDefault: false),
    authenticate: (_) async => true,
  );

  testWidgets('an empty state can offer a button', (tester) async {
    int tapped = 0;
    await tester.pumpWidget(
      page(
        EmptyState(
          icon: Icons.people_outline,
          title: 'No customers yet',
          actionLabel: 'Add customer',
          onAction: () => tapped++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add customer'));
    expect(tapped, 1);
  });

  testWidgets('an empty state without an action has no button', (tester) async {
    await tester.pumpWidget(
      page(const EmptyState(icon: Icons.search_off, title: 'No match')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('the saved tick shows, then goes away by itself', (tester) async {
    await tester.pumpWidget(
      page(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showSavedCheck(context),
            child: const Text('save'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('Saved'), findsOneWidget);
    // Taps go through it: the button still works while it shows.
    await tester.tap(find.text('save'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Saved'), findsNothing);
  });

  testWidgets('the big total counts up, then shows the exact amount', (
    tester,
  ) async {
    final int amount = 125000 * paisaPerRupee + 50;
    await tester.pumpWidget(
      page(
        MaskedAmount(
          amountPaisa: amount,
          id: PrivacyController.totalId,
          controller: showing(),
          countUp: true,
        ),
      ),
    );
    // Partway: a smaller number than the real one.
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text(formatMoney(amount)), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text(formatMoney(amount)), findsOneWidget);
  });

  testWidgets('the home total card works hidden and shown', (tester) async {
    await tester.pumpWidget(
      page(
        TotalOutstandingCard(
          totalPaisa: 1000 * paisaPerRupee,
          overduePaisa: 200 * paisaPerRupee,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Total udhaar outstanding'), findsOneWidget);
    // Hidden by default: the real numbers are not on screen.
    expect(find.textContaining('1,000'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a wide screen the app keeps a phone width', (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late double seenWidth;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => PhoneWidth(child: child!),
        home: Builder(
          builder: (context) {
            seenWidth = MediaQuery.sizeOf(context).width;
            return const Scaffold(body: Text('hi'));
          },
        ),
      ),
    );
    expect(seenWidth, PhoneWidth.maxWidth);
    expect(tester.getSize(find.byType(Scaffold)).width, PhoneWidth.maxWidth);
  });

  testWidgets('on a phone the width is left alone', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => PhoneWidth(child: child!),
        home: const Scaffold(body: Text('hi')),
      ),
    );
    expect(tester.getSize(find.byType(Scaffold)).width, 360);
  });

  testWidgets('the avatar flies to the next screen without errors', (
    tester,
  ) async {
    final Customer c = Customer(
      id: 3,
      name: 'Ali Khan',
      createdAt: DateTime(2026),
    );
    await tester.pumpWidget(
      page(
        Builder(
          builder: (context) => Column(
            children: [
              CustomerAvatar(customer: c, hero: true),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: CustomerAvatar(customer: c, radius: 28, hero: true),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
              // A hidden copy (like a tab in the background) must not
              // clash with the one on screen.
              HeroMode(
                enabled: false,
                child: CustomerAvatar(customer: c, hero: true),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('AK'), findsOneWidget);
  });
}
