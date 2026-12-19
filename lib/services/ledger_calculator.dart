import '../core/utils/date_format.dart';
import '../models/ledger_entry.dart';

// Works out a customer's numbers from their ledger entries.
// Pure functions only: no database, no screens. That makes them easy to
// test and safe to run in the background.

/// One udhaar, and how much of it is still unpaid after FIFO.
class CreditAllocation {
  /// The ledger entry this udhaar came from.
  final int? entryId;

  /// When the udhaar was given.
  final DateTime createdAt;

  /// When it should be paid back (a day).
  final DateTime dueDate;

  /// The full amount given, in paisa.
  final int originalPaisa;

  /// How much of it is still unpaid, in paisa.
  int remainingPaisa;

  /// When it was fully paid off. Null while something is still unpaid.
  DateTime? clearedAt;

  CreditAllocation({
    required this.entryId,
    required this.createdAt,
    required this.dueDate,
    required this.originalPaisa,
    required this.remainingPaisa,
    this.clearedAt,
  });

  bool get isOpen => remainingPaisa > 0;
}

/// Everything we know about a customer's khata after adding it all up.
class LedgerSummary {
  /// Owed now, in paisa (credit − payments − write-offs ± adjustments).
  /// Below 0 means an advance.
  final int balancePaisa;

  /// Every udhaar (oldest first) with what is still unpaid on it.
  final List<CreditAllocation> credits;

  /// Money paid beyond all udhaar so far (an advance), in paisa.
  final int advancePaisa;

  final int totalCreditPaisa;
  final int totalPaidPaisa;
  final int totalWrittenOffPaisa;

  final DateTime? lastActivityAt;
  final DateTime? lastPaymentAt;

  const LedgerSummary({
    required this.balancePaisa,
    required this.credits,
    required this.advancePaisa,
    required this.totalCreditPaisa,
    required this.totalPaidPaisa,
    required this.totalWrittenOffPaisa,
    required this.lastActivityAt,
    required this.lastPaymentAt,
  });

  /// The udhaar that are still (partly) unpaid, oldest first.
  List<CreditAllocation> get openCredits =>
      credits.where((c) => c.isOpen).toList();

  /// When the oldest still-unpaid udhaar was given. Null if none.
  DateTime? get oldestUnpaidAt {
    for (final CreditAllocation c in credits) {
      if (c.isOpen) return c.createdAt;
    }
    return null;
  }

  /// Unpaid money whose due date + grace days has passed, in paisa.
  int overduePaisa(DateTime now, {int graceDays = 0}) {
    int sum = 0;
    for (final CreditAllocation c in credits) {
      if (c.isOpen && isPastDue(c.dueDate, now, graceDays: graceDays)) {
        sum += c.remainingPaisa;
      }
    }
    return sum;
  }
}

/// True when `dueDate` + `graceDays` is before `now`'s day.
/// Due on 10 Dec with 1 grace day: still fine on 11 Dec, late on 12 Dec.
bool isPastDue(DateTime dueDate, DateTime now, {int graceDays = 0}) {
  return daysBetween(dueDate, now) > graceDays;
}

/// Adds up a customer's entries and matches payments to udhaar with
/// FIFO ("first in, first out"): every payment clears the OLDEST unpaid
/// udhaar first. That tells us how old the unpaid money really is.
///
/// Deleted entries are ignored. The entries can be in any order.
LedgerSummary summarizeLedger(List<LedgerEntry> entries) {
  // 1. Only real entries, oldest first. Same time? Lower id first.
  final List<LedgerEntry> sorted = entries.where((e) => !e.isDeleted).toList()
    ..sort((a, b) {
      final int byTime = a.createdAt.compareTo(b.createdAt);
      if (byTime != 0) return byTime;
      return (a.id ?? 0).compareTo(b.id ?? 0);
    });

  final List<CreditAllocation> credits = [];
  int advance = 0; // money paid before there was udhaar to clear
  int totalCredit = 0, totalPaid = 0, totalWrittenOff = 0;
  DateTime? lastActivity, lastPayment;

  for (final LedgerEntry e in sorted) {
    lastActivity = e.createdAt;
    if (e.type == EntryType.creditGiven) totalCredit += e.amountPaisa;
    if (e.type == EntryType.paymentReceived) {
      totalPaid += e.amountPaisa;
      lastPayment = e.createdAt;
    }
    if (e.type == EntryType.writeOff) totalWrittenOff += e.amountPaisa;

    final int signed = e.signedAmountPaisa;
    if (signed > 0) {
      // 2a. New udhaar. An earlier advance pays for it straight away.
      final int usedAdvance = advance < signed ? advance : signed;
      advance -= usedAdvance;
      final int remaining = signed - usedAdvance;
      credits.add(
        CreditAllocation(
          entryId: e.id,
          createdAt: e.createdAt,
          // An udhaar without a due date (e.g. an adjustment) is due
          // on the day it was given.
          dueDate: e.dueDate ?? dateOnly(e.createdAt),
          originalPaisa: signed,
          remainingPaisa: remaining,
          clearedAt: remaining == 0 ? e.createdAt : null,
        ),
      );
    } else {
      // 2b. Payment / write-off: clear the oldest unpaid udhaar first.
      int left = -signed;
      for (final CreditAllocation c in credits) {
        if (left == 0) break;
        if (!c.isOpen) continue;
        final int take = left < c.remainingPaisa ? left : c.remainingPaisa;
        c.remainingPaisa -= take;
        left -= take;
        if (c.remainingPaisa == 0) c.clearedAt = e.createdAt;
      }
      // Paid more than all the udhaar? The rest is an advance.
      advance += left;
    }
  }

  final int unpaid = credits.fold(0, (sum, c) => sum + c.remainingPaisa);
  return LedgerSummary(
    balancePaisa: unpaid - advance,
    credits: credits,
    advancePaisa: advance,
    totalCreditPaisa: totalCredit,
    totalPaidPaisa: totalPaid,
    totalWrittenOffPaisa: totalWrittenOff,
    lastActivityAt: lastActivity,
    lastPaymentAt: lastPayment,
  );
}
