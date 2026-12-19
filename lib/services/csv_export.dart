import '../core/utils/date_format.dart';
import '../models/customer.dart';
import 'analytics_service.dart';
import 'scoring_service.dart';

// CSV files (open in Excel or Google Sheets) for the Analytics export.
// Amounts are plain rupees with 2 decimals (12400.00) so a spreadsheet
// can add them up.

/// One CSV cell. Commas, quotes and new lines are wrapped in quotes.
/// A cell starting with = + - or @ gets a ' in front, so a spreadsheet
/// never runs it as a formula (a customer named "=SUM(...)" stays text).
String csvCell(Object? value) {
  String text = value?.toString() ?? '';
  if (text.isNotEmpty && '=+-@'.contains(text[0])) text = "'$text";
  if (text.contains(RegExp(r'[",\n\r]'))) {
    text = '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

/// Rows → CSV text (Windows-style line ends, which Excel likes).
String toCsv(List<List<Object?>> rows) =>
    rows.map((row) => row.map(csvCell).join(',')).join('\r\n');

/// Paisa → "12400.00" (keeps the minus sign for advances).
String csvRupees(int paisa) {
  final String sign = paisa < 0 ? '-' : '';
  final int abs = paisa.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// Every customer with their numbers and scores, biggest balance first.
String customersCsv(AnalyticsReport report) {
  final List<Customer> customers = report.customers.values.toList()
    ..sort((a, b) {
      final int byBalance = _balance(report, b).compareTo(_balance(report, a));
      return byBalance != 0 ? byBalance : a.name.compareTo(b.name);
    });
  return toCsv([
    [
      'Name',
      'Phone',
      'Balance (Rs)',
      'Oldest unpaid (days)',
      'Lifetime udhaar (Rs)',
      'Lifetime paid (Rs)',
      'Last payment',
      'Trust score',
      'Trust tier',
      'Loyalty score',
      'Segment',
      'Credit limit (Rs)',
      'Suggested limit (Rs)',
    ],
    for (final Customer c in customers) _customerRow(report, c),
  ]);
}

int _balance(AnalyticsReport report, Customer c) =>
    report.scores[c.id]?.metrics.balancePaisa ?? 0;

List<Object?> _customerRow(AnalyticsReport report, Customer c) {
  final CustomerScores? s = report.scores[c.id];
  final DateTime? lastPayment = s?.metrics.lastPaymentAt;
  final int? limit = c.creditLimitPaisa;
  final int? suggested = s?.suggestedLimitPaisa;
  return [
    c.name,
    c.phone ?? '',
    csvRupees(s?.metrics.balancePaisa ?? 0),
    s?.metrics.oldestUnpaidDays ?? '',
    csvRupees(s?.metrics.lifetimeCreditPaisa ?? 0),
    csvRupees(s?.metrics.lifetimePaidPaisa ?? 0),
    lastPayment == null ? '' : toDateOnlyString(lastPayment),
    s?.trust.score ?? '',
    s?.trust.tier?.letter ?? 'New',
    s?.loyalty.score ?? '',
    s?.segment.label ?? '',
    limit == null ? '' : csvRupees(limit),
    suggested == null ? '' : csvRupees(suggested),
  ];
}

/// The Analytics summary as "Item, Value" rows.
String summaryCsv(AnalyticsReport report, {required String shopName}) {
  final double? efficiency = report.collectionEfficiency;
  final double? recover = report.avgDaysToRecover;
  return toCsv([
    ['Item', 'Value'],
    ['Shop', shopName],
    ['From', toDateOnlyString(report.period.start)],
    [
      'To',
      toDateOnlyString(report.period.end.subtract(const Duration(days: 1))),
    ],
    ['Total outstanding (Rs)', csvRupees(report.totalOutstandingPaisa)],
    ['Overdue (Rs)', csvRupees(report.overduePaisa)],
    ['At risk (Rs)', csvRupees(report.atRiskPaisa)],
    ['Udhaar given (Rs)', csvRupees(report.givenPaisa)],
    ['Collected (Rs)', csvRupees(report.collectedPaisa)],
    ['Written off (Rs)', csvRupees(report.writtenOffPaisa)],
    ['Net change (Rs)', csvRupees(report.netChangePaisa)],
    ['Dues at start (Rs)', csvRupees(report.openingDuesPaisa)],
    [
      'Collection efficiency (%)',
      efficiency == null ? '' : efficiency.toStringAsFixed(1),
    ],
    [
      'Average days to recover',
      recover == null ? '' : recover.toStringAsFixed(1),
    ],
    ['Top 5 share of dues (%)', (report.top5Share * 100).toStringAsFixed(1)],
    ['Expected next 7 days (Rs)', csvRupees(report.forecast7Paisa)],
    ['Expected next 30 days (Rs)', csvRupees(report.forecast30Paisa)],
    for (final AgingTotal a in report.aging)
      [
        'Aging ${a.bucket.label} (Rs, customers)',
        '${csvRupees(a.amountPaisa)} (${a.customerIds.length})',
      ],
    for (final MonthTotals m in report.trend) ...[
      ['${_month(m.month)} given (Rs)', csvRupees(m.givenPaisa)],
      ['${_month(m.month)} collected (Rs)', csvRupees(m.collectedPaisa)],
    ],
  ]);
}

String _month(DateTime month) =>
    '${month.year}-${month.month.toString().padLeft(2, '0')}';
