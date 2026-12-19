import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/analytics_input.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import 'action_lists.dart';
import 'analytics_period.dart';
import 'analytics_service.dart';
import 'ledger_calculator.dart';
import 'scoring_service.dart';

// "Insights" (D5): a few sentences in plain words at the top of
// Analytics. Simple rules; at most 5, the most money at stake first.

/// How serious an insight is (sets its colour and icon).
enum InsightLevel { good, info, warning }

class Insight {
  final String text;
  final InsightLevel level;

  /// The money involved, to rank the insights.
  final int amountPaisa;

  /// The customers it is about (tap → list). Empty when it is general.
  final List<int> customerIds;

  const Insight(
    this.text,
    this.level,
    this.amountPaisa, {
    this.customerIds = const [],
  });
}

/// The most insights shown at once.
const int maxInsights = 5;

List<Insight> buildInsights(
  AnalyticsInput input,
  Map<int, CustomerScores> scores,
  Period period,
  List<ActionList> actionLists,
) {
  final DateTime now = input.now;
  final List<Insight> all = [];
  final Map<int, Customer> byId = {
    for (final Customer c in input.customers) c.id!: c,
  };

  // 1. Customers who crossed 30 days of unpaid udhaar this week.
  final DateTime today = dateOnly(now);
  final Period week = Period(
    today.subtract(const Duration(days: 6)),
    today.add(const Duration(days: 1)),
  );
  final crossed = crossedAge(input, days: 30, within: week);
  if (crossed.count > 0) {
    all.add(
      Insight(
        '${crossed.count} ${_customers(crossed.count)} crossed 30 days this '
        'week (${formatMoney(crossed.amountPaisa)}).',
        InsightLevel.warning,
        crossed.amountPaisa,
      ),
    );
  }

  // 2. Collection compared with the period just before.
  final Period before = period.previous();
  int collectedNow = 0, collectedBefore = 0;
  for (final List<LedgerEntry> entries in input.entries.values) {
    collectedNow += sumInPeriod(entries, EntryType.paymentReceived, period);
    collectedBefore += sumInPeriod(entries, EntryType.paymentReceived, before);
  }
  // A period that is still running is compared with the same number of
  // days before it, so the numbers are fair.
  if (collectedBefore > 0) {
    final int change =
        ((collectedNow - collectedBefore) / collectedBefore * 100).round();
    if (change.abs() >= 10) {
      final bool down = change < 0;
      all.add(
        Insight(
          'Collection is ${down ? 'down' : 'up'} ${change.abs()}% vs the '
          '${before.days} days before.',
          down ? InsightLevel.warning : InsightLevel.good,
          (collectedNow - collectedBefore).abs(),
        ),
      );
    }
  }

  // 3. Broken promises in a row (2 or more), one insight per customer.
  scores.forEach((id, s) {
    final int inARow = s.metrics.brokenInARow;
    final Customer? c = byId[id];
    if (c == null || inARow < 2 || !s.metrics.owesMoney) return;
    all.add(
      Insight(
        '${c.name} has broken $inARow promises in a row. '
        'Consider stopping credit.',
        InsightLevel.warning,
        s.metrics.balancePaisa,
        customerIds: [id],
      ),
    );
  });

  // 4. Concentration risk.
  int total = 0;
  final List<MapEntry<int, int>> balances = [];
  for (final Customer c in input.customers) {
    final int b = summarizeLedger(input.entriesOf(c.id!)).balancePaisa;
    if (b > 0) {
      total += b;
      balances.add(MapEntry(c.id!, b));
    }
  }
  balances.sort((a, b) => b.value.compareTo(a.value));
  final List<MapEntry<int, int>> top = balances.take(5).toList();
  final int topSum = top.fold(0, (sum, e) => sum + e.value);
  if (balances.length > 5 && total > 0 && topSum / total > 0.5) {
    all.add(
      Insight(
        'Top 5 customers hold ${(topSum / total * 100).round()}% of all udhaar.',
        InsightLevel.warning,
        topSum,
        customerIds: [for (final MapEntry<int, int> e in top) e.key],
      ),
    );
  }

  // 5. Money stuck for more than 90 days.
  int old = 0;
  final List<int> oldIds = [];
  for (final Customer c in input.customers) {
    final LedgerSummary s = summarizeLedger(input.entriesOf(c.id!));
    int mine = 0;
    for (final CreditAllocation credit in s.openCredits) {
      if (AgingBucket.of(daysBetween(credit.createdAt, now)) ==
          AgingBucket.days90plus) {
        mine += credit.remainingPaisa;
      }
    }
    if (mine > 0) {
      old += mine;
      oldIds.add(c.id!);
    }
  }
  if (old > 0) {
    all.add(
      Insight(
        '${formatMoney(old)} is more than 90 days old '
        '(${oldIds.length} ${_customers(oldIds.length)}).',
        InsightLevel.warning,
        old,
        customerIds: oldIds,
      ),
    );
  }

  // 6. Customers going quiet.
  final ActionList quiet = actionLists.firstWhere(
    (l) => l.kind == ActionListKind.disappearing,
  );
  if (quiet.items.isNotEmpty) {
    all.add(
      Insight(
        '${quiet.items.length} ${_customers(quiet.items.length)} with dues '
        "haven't come for ${input.settings.disappearingAfterDays}+ days "
        '(${formatMoney(quiet.totalPaisa)}).',
        InsightLevel.warning,
        quiet.totalPaisa,
        customerIds: quiet.customerIds,
      ),
    );
  }

  all.sort((a, b) => b.amountPaisa.compareTo(a.amountPaisa));
  return all.take(maxInsights).toList();
}

String _customers(int n) => n == 1 ? 'customer' : 'customers';
