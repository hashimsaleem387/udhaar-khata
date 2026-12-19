import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';

// Decides what happened to a promise to pay ("Customer kab dega?").
// A pure function: give it the promise and the payments, get the status.

/// The result of checking one promise.
class PromiseOutcome {
  final PromiseStatus status;

  /// When it was decided (null while still pending).
  final DateTime? resolvedAt;

  const PromiseOutcome(this.status, [this.resolvedAt]);
}

/// The last moment a payment still counts: promised time + grace days.
DateTime promiseDeadline(PaymentPromise promise, int graceDays) =>
    promise.promisedAt.add(Duration(days: graceDays));

/// Checks a PENDING promise against the customer's payments:
/// - paid the promised amount (or cleared the whole balance) by the
///   deadline -> kept
/// - deadline passed, paid some -> partly kept
/// - deadline passed, paid nothing -> broken
/// - otherwise -> still pending
///
/// Only payments made after the promise was given and before the
/// deadline count. `balancePaisa` is what the customer owes right now.
PromiseOutcome evaluatePromise(
  PaymentPromise promise, {
  required List<LedgerEntry> payments,
  required int balancePaisa,
  required DateTime now,
  required int graceDays,
}) {
  final DateTime deadline = promiseDeadline(promise, graceDays);

  // The payments that count, oldest first.
  final List<LedgerEntry> counted =
      payments
          .where(
            (e) =>
                e.type == EntryType.paymentReceived &&
                !e.isDeleted &&
                !e.createdAt.isBefore(promise.createdAt) &&
                !e.createdAt.isAfter(deadline),
          )
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  // Add them up; kept as soon as the promised amount is reached.
  int paid = 0;
  for (final LedgerEntry payment in counted) {
    paid += payment.amountPaisa;
    if (paid >= promise.amountPaisa) {
      return PromiseOutcome(PromiseStatus.kept, payment.createdAt);
    }
  }

  // Paid less than promised, but nothing is owed any more: also kept.
  if (paid > 0 && balancePaisa <= 0) {
    return PromiseOutcome(PromiseStatus.kept, counted.last.createdAt);
  }

  // Deadline not reached yet: wait.
  if (!now.isAfter(deadline)) {
    return const PromiseOutcome(PromiseStatus.pending);
  }

  return PromiseOutcome(
    paid > 0 ? PromiseStatus.partiallyKept : PromiseStatus.broken,
    deadline,
  );
}
