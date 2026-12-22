import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/entry_item.dart';
import '../models/ledger_entry.dart';
import '../models/scores.dart';
import 'action_lists.dart';
import 'analytics_service.dart';
import 'insights_service.dart';
import 'scoring_service.dart';

// PDF files: a customer's statement (khata) and the Analytics report.
// Made with the `pdf` package, all on the phone; nothing is uploaded.

/// The built-in PDF font only has Latin letters. This swaps the common
/// "fancy" characters for plain ones and anything else (e.g. Urdu
/// letters) for "?", so the PDF never shows empty boxes.
String pdfSafe(String text) {
  const Map<String, String> plain = {
    '–': '-',
    '—': '-',
    '‘': "'",
    '’': "'",
    '“': '"',
    '”': '"',
    '…': '...',
    '→': '->',
    '↑': '^',
    '•': '·',
  };
  final StringBuffer out = StringBuffer();
  for (final int rune in text.runes) {
    final String char = String.fromCharCode(rune);
    if (plain.containsKey(char)) {
      out.write(plain[char]);
    } else {
      out.write(rune <= 0xff ? char : '?');
    }
  }
  return out.toString();
}

/// One line of the statement table.
class StatementLine {
  final DateTime date;
  final String details;

  /// What raised the balance (udhaar, adjustment). 0 if none.
  final int addedPaisa;

  /// What lowered it (payment, write-off). 0 if none.
  final int paidPaisa;
  final int balancePaisa;

  const StatementLine(
    this.date,
    this.details,
    this.addedPaisa,
    this.paidPaisa,
    this.balancePaisa,
  );
}

/// The statement lines, oldest first, with the balance after each one.
/// Deleted entries are left out.
List<StatementLine> statementLines(List<LedgerEntry> entries) {
  final List<LedgerEntry> live = entries.where((e) => !e.isDeleted).toList()
    ..sort((a, b) {
      final int byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : (a.id ?? 0).compareTo(b.id ?? 0);
    });
  int balance = 0;
  return [
    for (final LedgerEntry e in live)
      () {
        balance += e.signedAmountPaisa;
        final String note = (e.note ?? '').trim();
        return StatementLine(
          e.createdAt,
          [
            // "Udhaar given · Atta", then each item on its own line:
            // "  Ghee 2kg  Rs 1,000".
            [e.type.label, if (note.isNotEmpty) note].join(' · '),
            for (final EntryItem i in e.items)
              '  ${i.text}  ${formatMoney(i.pricePaisa)}',
          ].join('\n'),
          e.increasesDue ? e.amountPaisa : 0,
          e.increasesDue ? 0 : e.amountPaisa,
          balance,
        );
      }(),
  ];
}

final PdfColor _brand = PdfColor.fromInt(0xFF00695C);
final PdfColor _light = PdfColor.fromInt(0xFFE0F2F1);
final PdfColor _grey = PdfColor.fromInt(0xFF5F6B76);

pw.Widget _header(AppSettings settings, String title, String subtitle) {
  final String phone = settings.shopPhone.trim();
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        pdfSafe(settings.shopName),
        style: pw.TextStyle(
          fontSize: 20,
          fontWeight: pw.FontWeight.bold,
          color: _brand,
        ),
      ),
      if (phone.isNotEmpty)
        pw.Text(pdfSafe(phone), style: pw.TextStyle(color: _grey)),
      pw.SizedBox(height: 12),
      pw.Text(
        pdfSafe(title),
        style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
      ),
      pw.Text(pdfSafe(subtitle), style: pw.TextStyle(color: _grey)),
      pw.Divider(color: _brand),
    ],
  );
}

pw.Widget _footer(pw.Context context, DateTime now) {
  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(
        'Made with Udhaar Khata on ${formatDateTime(now)}',
        style: pw.TextStyle(fontSize: 8, color: _grey),
      ),
      pw.Text(
        'Page ${context.pageNumber} of ${context.pagesCount}',
        style: pw.TextStyle(fontSize: 8, color: _grey),
      ),
    ],
  );
}

/// A two-column box of "label: value" pairs.
pw.Widget _facts(List<(String, String)> facts) {
  return pw.Container(
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(color: _light),
    child: pw.Column(
      children: [
        for (final (String label, String value) in facts)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(pdfSafe(label)),
                pw.Text(
                  pdfSafe(value),
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

pw.Widget _table(
  List<String> headers,
  List<List<String>> rows, {
  Set<int> rightAligned = const {},
}) {
  return pw.TableHelper.fromTextArray(
    headers: [for (final String h in headers) pdfSafe(h)],
    data: [
      for (final List<String> row in rows)
        [for (final String c in row) pdfSafe(c)],
    ],
    headerStyle: pw.TextStyle(
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
      fontSize: 9,
    ),
    headerDecoration: pw.BoxDecoration(color: _brand),
    cellStyle: const pw.TextStyle(fontSize: 9),
    cellAlignments: {
      for (final int i in rightAligned) i: pw.Alignment.centerRight,
    },
    oddRowDecoration: pw.BoxDecoration(color: _light),
  );
}

pw.Widget _heading(String text) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
  child: pw.Text(
    pdfSafe(text),
    style: pw.TextStyle(
      fontSize: 13,
      fontWeight: pw.FontWeight.bold,
      color: _brand,
    ),
  ),
);

String _money0(int paisa) => paisa == 0 ? '' : formatMoney(paisa);

/// A customer's statement: their details, a summary, and every entry
/// with the balance after it.
Future<Uint8List> statementPdf({
  required Customer customer,
  required List<LedgerEntry> entries,
  required AppSettings settings,
  required DateTime now,
}) {
  final List<StatementLine> lines = statementLines(entries);
  final int balance = lines.isEmpty ? 0 : lines.last.balancePaisa;
  final int given = lines.fold(0, (sum, l) => sum + l.addedPaisa);
  final int paid = lines.fold(0, (sum, l) => sum + l.paidPaisa);
  final String? phone = customer.phone;

  final pw.Document doc = pw.Document(
    title: pdfSafe('Statement - ${customer.name}'),
    author: pdfSafe(settings.shopName),
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (context) => context.pageNumber == 1
          ? _header(
              settings,
              'Statement of account',
              '${customer.name}${phone == null ? '' : ' · $phone'}'
                  ' · up to ${formatDate(now)}',
            )
          : pw.SizedBox(),
      footer: (context) => _footer(context, now),
      build: (context) => [
        _facts([
          (
            balance < 0 ? 'Paid in advance' : 'Balance due',
            formatMoney(balance.abs()),
          ),
          ('Total udhaar', formatMoney(given)),
          ('Total paid', formatMoney(paid)),
          ('Entries', '${lines.length}'),
        ]),
        pw.SizedBox(height: 12),
        if (lines.isEmpty)
          pw.Text('No entries yet.')
        else
          _table(
            ['Date', 'Details', 'Udhaar', 'Paid', 'Balance'],
            [
              for (final StatementLine l in lines)
                [
                  formatDate(l.date),
                  l.details,
                  _money0(l.addedPaisa),
                  _money0(l.paidPaisa),
                  formatMoney(l.balancePaisa),
                ],
            ],
            rightAligned: {2, 3, 4},
          ),
      ],
    ),
  );
  return doc.save();
}

/// The Analytics report: summary numbers, aging, insights, action lists,
/// segments, and the customer list with scores.
Future<Uint8List> analyticsPdf({
  required AnalyticsReport report,
  required AppSettings settings,
}) {
  final double? efficiency = report.collectionEfficiency;
  final double? recover = report.avgDaysToRecover;
  final List<CustomerScores> owing =
      report.scores.values.where((s) => s.metrics.owesMoney).toList()..sort(
        (a, b) => b.metrics.balancePaisa.compareTo(a.metrics.balancePaisa),
      );

  final pw.Document doc = pw.Document(
    title: 'Udhaar Khata analytics',
    author: pdfSafe(settings.shopName),
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (context) => context.pageNumber == 1
          ? _header(settings, 'Analytics report', report.period.label)
          : pw.SizedBox(),
      footer: (context) => _footer(context, report.now),
      build: (context) => [
        _facts([
          ('Total outstanding', formatMoney(report.totalOutstandingPaisa)),
          ('Overdue', formatMoney(report.overduePaisa)),
          ('At risk (90+ days, tier D/E)', formatMoney(report.atRiskPaisa)),
          ('Udhaar given', formatMoney(report.givenPaisa)),
          ('Collected', formatMoney(report.collectedPaisa)),
          ('Written off', formatMoney(report.writtenOffPaisa)),
          ('Net change', formatMoney(report.netChangePaisa)),
          (
            'Collection efficiency',
            efficiency == null ? '-' : '${efficiency.toStringAsFixed(1)}%',
          ),
          (
            'Average days to recover',
            recover == null ? '-' : recover.toStringAsFixed(1),
          ),
          (
            'Top 5 customers hold',
            '${(report.top5Share * 100).round()}% of dues',
          ),
          ('Expected next 7 days', formatMoney(report.forecast7Paisa)),
          ('Expected next 30 days', formatMoney(report.forecast30Paisa)),
        ]),
        if (report.insights.isNotEmpty) ...[
          _heading('Insights'),
          for (final Insight i in report.insights)
            pw.Bullet(text: pdfSafe(i.text)),
        ],
        _heading('Aging (how old the unpaid udhaar is)'),
        _table(
          ['Age', 'Amount', 'Customers'],
          [
            for (final AgingTotal a in report.aging)
              [
                a.bucket.label,
                formatMoney(a.amountPaisa),
                '${a.customerIds.length}',
              ],
          ],
          rightAligned: {1, 2},
        ),
        _heading('Udhaar given vs collected'),
        _table(
          ['Month', 'Given', 'Collected'],
          [
            for (final MonthTotals m in report.trend)
              [
                '${_monthName(m.month)} ${m.month.year}',
                formatMoney(m.givenPaisa),
                formatMoney(m.collectedPaisa),
              ],
          ],
          rightAligned: {1, 2},
        ),
        _heading('To do'),
        _table(
          ['List', 'Customers', 'Amount'],
          [
            for (final ActionList l in report.actionLists)
              [l.kind.title, '${l.items.length}', formatMoney(l.totalPaisa)],
          ],
          rightAligned: {1, 2},
        ),
        _heading('Customer groups'),
        _table(
          ['Group', 'Customers', 'What to do'],
          [
            for (final MapEntry<CustomerSegment, List<int>> e
                in report.segments.entries)
              [e.key.label, '${e.value.length}', e.key.advice],
          ],
          rightAligned: {1},
        ),
        _heading('Customers who owe money'),
        if (owing.isEmpty)
          pw.Text('Nobody owes money.')
        else
          _table(
            ['Name', 'Balance', 'Oldest', 'Trust', 'Group'],
            [
              for (final CustomerScores s in owing)
                [
                  report.customers[s.metrics.customerId]?.name ?? '',
                  formatMoney(s.metrics.balancePaisa),
                  s.metrics.oldestUnpaidDays == null
                      ? ''
                      : '${s.metrics.oldestUnpaidDays} days',
                  s.trust.isNew
                      ? 'New'
                      : '${s.trust.tier!.letter} (${s.trust.score})',
                  s.segment.label,
                ],
            ],
            rightAligned: {1, 2},
          ),
      ],
    ),
  );
  return doc.save();
}

String _monthName(DateTime month) => formatDate(month).split(' ')[1];
