import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/analytics_input.dart';
import 'package:udhaar_khata/models/app_settings.dart';
import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/ledger_entry.dart';
import 'package:udhaar_khata/services/analytics_period.dart';
import 'package:udhaar_khata/services/analytics_service.dart';
import 'package:udhaar_khata/services/csv_export.dart';
import 'package:udhaar_khata/services/file_share.dart';
import 'package:udhaar_khata/services/pdf_export.dart';
import 'package:udhaar_khata/widgets/masked_text.dart';

/// CSV and PDF exports, and hiding amounts inside sentences.
void main() {
  final DateTime now = DateTime(2026, 12, 20, 12);

  LedgerEntry entry(
    EntryType type,
    int paisa,
    DateTime at, {
    String? note,
    bool deleted = false,
  }) => LedgerEntry(
    customerId: 1,
    type: type,
    amountPaisa: paisa,
    createdAt: at,
    note: note,
    isDeleted: deleted,
  );

  final List<LedgerEntry> entries = [
    // Given in any order: the statement sorts them.
    entry(EntryType.paymentReceived, 40000, DateTime(2026, 12, 10)),
    entry(EntryType.creditGiven, 100000, DateTime(2026, 12, 1), note: 'Atta'),
    entry(EntryType.creditGiven, 999900, DateTime(2026, 12, 5), deleted: true),
    entry(EntryType.writeOff, 10000, DateTime(2026, 12, 15)),
  ];

  group('CSV', () {
    test('cells are quoted when needed and formulas are disarmed', () {
      expect(csvCell('Ali'), 'Ali');
      expect(csvCell('Khan, Ali'), '"Khan, Ali"');
      expect(csvCell('5" pipe'), '"5"" pipe"');
      expect(csvCell('=SUM(A1)'), "'=SUM(A1)");
      expect(csvCell('-5'), "'-5");
      expect(csvCell(null), '');
      expect(
        toCsv([
          ['a', 'b'],
          [1, 'x,y'],
        ]),
        'a,b\r\n1,"x,y"',
      );
    });

    test('rupees with 2 decimals', () {
      expect(csvRupees(1240000), '12400.00');
      expect(csvRupees(1250), '12.50');
      expect(csvRupees(5), '0.05');
      expect(csvRupees(-50000), '-500.00');
    });

    test('customer list and summary from a report', () {
      final AnalyticsReport report = buildReport(
        AnalyticsRequest(
          AnalyticsInput(
            customers: [
              Customer(id: 1, name: 'Ali, Raza', createdAt: DateTime(2026)),
              Customer(id: 2, name: 'Bilal', createdAt: DateTime(2026)),
            ],
            entries: {
              1: entries,
              2: [
                LedgerEntry(
                  customerId: 2,
                  type: EntryType.creditGiven,
                  amountPaisa: 200000,
                  createdAt: DateTime(2026, 12, 2),
                ),
              ],
            },
            promises: const {},
            settings: const AppSettings(),
            now: now,
          ),
          periodFor(AnalyticsPeriod.thisMonth, now),
        ),
      );
      final List<String> lines = customersCsv(report).split('\r\n');
      expect(lines.first, startsWith('Name,Phone,Balance (Rs)'));
      // Biggest balance first: Bilal Rs 2,000, then Ali Rs 500.
      expect(lines[1], startsWith('Bilal,,2000.00,18,'));
      expect(lines[2], startsWith('"Ali, Raza",,500.00,'));
      expect(lines[1], contains(',New,'));

      final String summary = summaryCsv(report, shopName: 'Kohasar Mart');
      expect(summary, contains('Shop,Kohasar Mart'));
      expect(summary, contains('Total outstanding (Rs),2500.00'));
      expect(summary, contains('From,2026-12-01'));
      expect(summary, contains('To,2026-12-20'));
    });
  });

  group('PDF', () {
    test('statement lines: oldest first, running balance, no deleted', () {
      final List<StatementLine> lines = statementLines(entries);
      expect(lines.map((l) => l.balancePaisa), [100000, 60000, 50000]);
      expect(lines.first.details, 'Udhaar given · Atta');
      expect(lines.first.addedPaisa, 100000);
      expect(lines[1].paidPaisa, 40000);
      expect(lines[2].details, 'Written off');
    });

    test('text the PDF font cannot draw is replaced', () {
      expect(pdfSafe('1 Dec – 20 Dec'), '1 Dec - 20 Dec');
      expect(pdfSafe('Café · Rs 500'), 'Café · Rs 500');
      expect(pdfSafe('زاہد Khan'), '???? Khan');
    });

    test('a statement and a report are real PDF files', () async {
      const AppSettings settings = AppSettings(shopPhone: '0300-1234567');
      final Uint8List statement = await statementPdf(
        customer: Customer(
          id: 1,
          name: 'زاہد Khan',
          phone: '+923001234567',
          createdAt: DateTime(2026),
        ),
        entries: entries,
        settings: settings,
        now: now,
      );
      expect(ascii.decode(statement.sublist(0, 5)), '%PDF-');

      final AnalyticsReport report = buildReport(
        AnalyticsRequest(
          AnalyticsInput(
            customers: [
              Customer(id: 1, name: 'Ali', createdAt: DateTime(2026)),
            ],
            entries: {1: entries},
            promises: const {},
            settings: settings,
            now: now,
          ),
          periodFor(AnalyticsPeriod.thisMonth, now),
        ),
      );
      final Uint8List pdf = await analyticsPdf(
        report: report,
        settings: settings,
      );
      expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
    });
  });

  test('file names are safe', () {
    expect(fileSlug('Zahid Khan'), 'zahid_khan');
    expect(fileSlug("O'Brien & Sons!"), 'o_brien_sons');
    expect(fileSlug('زاہد'), 'customer');
  });

  test('amounts inside sentences can be hidden', () {
    expect(
      hideMoneyIn('5 customers crossed 30 days (Rs 23,400).'),
      '5 customers crossed 30 days (Rs ••••••).',
    );
    expect(
      hideMoneyIn('Promised Rs 12.50 today, owes Rs -500'),
      'Promised Rs •••••• today, owes Rs ••••••',
    );
    expect(hideMoneyIn('Top 5 hold 62% of udhaar'), 'Top 5 hold 62% of udhaar');
  });
}
