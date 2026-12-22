import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:udhaar_khata/core/theme/app_theme.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/entry_item.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/models/scores.dart';
import 'package:udhaar_khata/screens/entry_form_screen.dart';
import 'package:udhaar_khata/services/customer_status.dart';
import 'package:udhaar_khata/widgets/backup_reminder_card.dart';
import 'package:udhaar_khata/widgets/customer_header.dart';
import 'package:udhaar_khata/widgets/customer_tile.dart';
import 'package:udhaar_khata/widgets/ledger_entry_tile.dart';

/// Draws the busiest parts of the app on a SMALL phone (360 dp wide)
/// with normal, large and very large text. Any "overflowed by N pixels"
/// makes the test fail, so the stripes never come back.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  // A long name, a big balance, everything switched on.
  final Customer customer = Customer(
    id: 7,
    name: 'Muhammad Abdul Rehman Qureshi (Rickshaw Wala)',
    phone: '+923001234567',
    createdAt: DateTime(2026, 1, 1),
    balancePaisa: rupeesPaisa(125000),
    lastActivityAt: DateTime(2026, 12, 20, 19, 1),
  );
  const TrustScore trust = TrustScore(score: 72, tier: TrustTier.b);

  final LedgerEntry busyEntry = LedgerEntry(
    id: 1,
    customerId: 7,
    type: EntryType.creditGiven,
    amountPaisa: rupeesPaisa(125000),
    createdAt: DateTime(2026, 12, 20, 19, 1),
    dueDate: DateTime(2026, 12, 27),
    editedAt: DateTime(2026, 12, 21),
    note: 'Sent with his son, will pay after the wedding season ends',
    items: const [
      EntryItem(text: 'Desi ghee 2kg (Dalda tin)', pricePaisa: 400000),
      EntryItem(text: 'Basmati rice super kernel 10kg', pricePaisa: 8500000),
    ],
  );

  for (final double scale in [1.0, 1.3, 2.0]) {
    group('360 dp wide, text x$scale', () {
      Future<void> show(WidgetTester tester, Widget child) async {
        tester.view.physicalSize = const Size(360 * 3, 780 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            builder: (context, app) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: app!,
            ),
            home: child,
          ),
        );
        await tester.pump();
      }

      Widget page(Widget child) =>
          Scaffold(body: SingleChildScrollView(child: child));

      testWidgets('customer header', (tester) async {
        for (final CustomerStatus status in CustomerStatus.values) {
          await show(
            tester,
            page(
              Padding(
                padding: const EdgeInsets.all(32),
                child: CustomerSummary(
                  customer: customer,
                  status: status,
                  privacyId: 'customer:7',
                  trust: trust,
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          // The status chip is fully visible.
          expect(find.text(status.label), findsOneWidget);
        }
      });

      testWidgets('call / WhatsApp / SMS / Reminders / Settings', (
        tester,
      ) async {
        await show(
          tester,
          page(
            Padding(
              padding: const EdgeInsets.all(32),
              child: ActionStrip(
                actions: [
                  for (final String l in [
                    'Call',
                    'WhatsApp',
                    'SMS',
                    'Reminders',
                    'Settings',
                  ])
                    StripAction(Icons.star, l, () {}),
                ],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        // Each word stays on one line (never "WhatsAp p").
        final double oneLine = tester.getSize(find.text('Call')).height;
        expect(tester.getSize(find.text('WhatsApp')).height, oneLine);
        expect(tester.getSize(find.text('Reminders')).height, oneLine);
      });

      testWidgets('history row with everything', (tester) async {
        await show(
          tester,
          page(
            LedgerEntryTile(
              entry: busyEntry,
              balanceAfterPaisa: rupeesPaisa(9999999),
              privacyId: 'customer:7',
              onTap: () {},
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        // "due 27 Dec 2026" is one piece: it may move down, never split.
        // (Checked at normal size only: the test font draws every letter
        // as a full square, about twice as wide as the real font, so at
        // big sizes it is simply wider than the screen in tests.)
        if (scale == 1.0) {
          final double oneLine = tester
              .getSize(find.text('Udhaar given'))
              .height;
          final double due = tester
              .getSize(find.text(' · due 27 Dec 2026'))
              .height;
          expect(due, lessThan(oneLine * 1.5));
        }

        // Open the items.
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('customer list row with badges', (tester) async {
        await show(
          tester,
          page(
            CustomerTile(
              customer: customer,
              status: CustomerStatus.brokenPromise,
              showStatusBadge: true,
              trust: trust,
              onTap: () {},
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('backup banner', (tester) async {
        await show(
          tester,
          page(
            BackupReminderCard(
              lastBackupAt: DateTime(2026, 12, 1),
              onBackUp: () {},
              onLater: () {},
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Back up'), findsOneWidget);
      });

      testWidgets('udhaar form, items side', (tester) async {
        await show(
          tester,
          EntryFormScreen(customer: customer, type: EntryType.creditGiven),
        );
        await tester.tap(find.text('Items'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Basmati rice super kernel 10kg',
        );
        await tester.enterText(find.byType(TextFormField).at(1), '9999999');
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    });
  }
}

/// Whole rupees to paisa (short name for the test data).
int rupeesPaisa(int rupees) => rupees * 100;
