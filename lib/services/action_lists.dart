import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/analytics_input.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import 'analytics_period.dart';
import 'customer_metrics.dart';
import 'ledger_calculator.dart';
import 'scoring_service.dart';

// "What I need to do today" (D2): short lists of customers to act on.
// Each list can be sent straight to bulk reminders.

/// Which action list it is.
enum ActionListKind {
  promisesDue,
  pastDue,
  brokenPromises,
  paidNothing,
  oldDues,
  disappearing,
  overLimit;

  String get title {
    switch (this) {
      case ActionListKind.promisesDue:
        return 'Promises due today / tomorrow';
      case ActionListKind.pastDue:
        return 'Due date reached or crossed';
      case ActionListKind.brokenPromises:
        return 'Broken promises';
      case ActionListKind.paidNothing:
        return 'Paid nothing this month';
      case ActionListKind.oldDues:
        return 'Still owes from earlier months';
      case ActionListKind.disappearing:
        return 'Disappearing customers';
      case ActionListKind.overLimit:
        return 'Limit crossed';
    }
  }
}

/// One customer in an action list, with the reason in a few words.
class ActionItem {
  final int customerId;

  /// e.g. "12 days overdue" or "Promised Rs 2,000 today".
  final String detail;

  /// The money at stake, for sorting (biggest first).
  final int amountPaisa;

  const ActionItem(this.customerId, this.detail, this.amountPaisa);
}

class ActionList {
  final ActionListKind kind;
  final List<ActionItem> items;

  const ActionList(this.kind, this.items);

  int get totalPaisa => items.fold(0, (sum, i) => sum + i.amountPaisa);
  List<int> get customerIds => [for (final ActionItem i in items) i.customerId];
}

/// Builds all seven lists. Each one is sorted, biggest amount first
/// (broken promises: latest first).
List<ActionList> buildActionLists(
  AnalyticsInput input,
  Map<int, CustomerScores> scores,
) {
  final DateTime now = input.now;
  final DateTime today = dateOnly(now);
  final DateTime dayAfterTomorrow = today.add(const Duration(days: 2));
  final DateTime monthStart = DateTime(now.year, now.month);
  final int grace = input.settings.graceDays;
  final int quietDays = input.settings.disappearingAfterDays;

  final Map<ActionListKind, List<ActionItem>> lists = {
    for (final ActionListKind k in ActionListKind.values) k: [],
  };
  // Broken promises are sorted by date, so keep the dates alongside.
  final Map<int, DateTime> brokenAt = {};

  for (final Customer c in input.customers) {
    final int id = c.id!;
    final List<LedgerEntry> entries = input.entriesOf(id);
    final LedgerSummary summary = summarizeLedger(entries);
    final int balance = summary.balancePaisa;

    // 1. Pending promises for today or tomorrow.
    for (final PaymentPromise p in input.promisesOf(id)) {
      if (p.status != PromiseStatus.pending) continue;
      if (p.promisedAt.isBefore(today) ||
          !p.promisedAt.isBefore(dayAfterTomorrow)) {
        continue;
      }
      final String day = dateOnly(p.promisedAt) == today ? 'today' : 'tomorrow';
      lists[ActionListKind.promisesDue]!.add(
        ActionItem(
          id,
          'Promised ${formatMoney(p.amountPaisa)} $day',
          p.amountPaisa,
        ),
      );
    }

    // 2. The latest broken promise (only if they still owe).
    final List<PaymentPromise> broken = input
        .promisesOf(id)
        .where((p) => p.status == PromiseStatus.broken)
        .toList();
    if (broken.isNotEmpty && balance > 0) {
      broken.sort((a, b) => b.promisedAt.compareTo(a.promisedAt));
      brokenAt[id] = broken.first.promisedAt;
      final String count = broken.length == 1
          ? ''
          : ' · ${broken.length} broken in all';
      lists[ActionListKind.brokenPromises]!.add(
        ActionItem(
          id,
          'Broke a promise on ${formatDate(broken.first.promisedAt)}$count',
          balance,
        ),
      );
    }

    if (balance <= 0) continue;

    // 3. Past the due date (+ grace).
    final int overdue = summary.overduePaisa(now, graceDays: grace);
    if (overdue > 0) {
      int late = 0;
      for (final CreditAllocation credit in summary.openCredits) {
        if (isPastDue(credit.dueDate, now, graceDays: grace)) {
          late = daysBetween(credit.dueDate, now);
          break; // the oldest one is the latest
        }
      }
      lists[ActionListKind.pastDue]!.add(
        ActionItem(id, '$late days overdue · ${formatMoney(overdue)}', overdue),
      );
    }

    // 4. Owed money at the start of this month and paid nothing since.
    final int startBalance = balanceBefore(entries, monthStart);
    final bool paidThisMonth = entries.any(
      (e) =>
          e.type == EntryType.paymentReceived &&
          !e.isDeleted &&
          !e.createdAt.isBefore(monthStart),
    );
    if (startBalance > 0 && !paidThisMonth) {
      lists[ActionListKind.paidNothing]!.add(
        ActionItem(
          id,
          'Owed ${formatMoney(startBalance)} on ${formatDate(monthStart)}',
          balance,
        ),
      );
    }

    // 5. Unpaid udhaar given before this month (FIFO).
    final int fromBefore = summary.openCredits
        .where((credit) => credit.createdAt.isBefore(monthStart))
        .fold(0, (sum, credit) => sum + credit.remainingPaisa);
    if (fromBefore > 0) {
      lists[ActionListKind.oldDues]!.add(
        ActionItem(
          id,
          '${formatMoney(fromBefore)} from earlier months',
          fromBefore,
        ),
      );
    }

    // 6. No entry for a long time while still owing.
    final DateTime? last = summary.lastActivityAt;
    if (last != null && daysBetween(last, now) >= quietDays) {
      lists[ActionListKind.disappearing]!.add(
        ActionItem(id, 'No visit for ${daysBetween(last, now)} days', balance),
      );
    }

    // 7. Balance above the credit limit.
    final int? limit = c.creditLimitPaisa;
    if (limit != null && limit > 0 && balance > limit) {
      lists[ActionListKind.overLimit]!.add(
        ActionItem(
          id,
          '${formatMoney(balance - limit)} over the ${formatMoney(limit)} limit',
          balance,
        ),
      );
    }
  }

  return [
    for (final ActionListKind kind in ActionListKind.values)
      ActionList(
        kind,
        lists[kind]!..sort(
          kind == ActionListKind.brokenPromises
              ? (a, b) =>
                    brokenAt[b.customerId]!.compareTo(brokenAt[a.customerId]!)
              : (a, b) => b.amountPaisa.compareTo(a.amountPaisa),
        ),
      ),
  ];
}

/// Customers who reached more than `days` days of oldest unpaid udhaar
/// between `from` and `to` (e.g. "crossed 30 days this week"), with the
/// money involved.
({int count, int amountPaisa}) crossedAge(
  AnalyticsInput input, {
  required int days,
  required Period within,
}) {
  int count = 0, amount = 0;
  for (final Customer c in input.customers) {
    final LedgerSummary summary = summarizeLedger(input.entriesOf(c.id!));
    if (summary.balancePaisa <= 0) continue;
    final DateTime? oldest = summary.oldestUnpaidAt;
    if (oldest == null) continue;
    // The day it became more than `days` days old.
    final DateTime crossed = dateOnly(oldest).add(Duration(days: days + 1));
    if (within.contains(crossed) && !crossed.isAfter(input.now)) {
      count++;
      amount += summary.balancePaisa;
    }
  }
  return (count: count, amountPaisa: amount);
}
