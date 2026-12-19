import '../services/promise_times.dart';
import 'payment_promise.dart';

/// The choices on the "Customer kab dega?" part of a form, before they
/// are saved as a PaymentPromise.
class PromiseDraft {
  /// When they will pay. Null = no promise.
  final DateTime? promisedAt;

  /// The quick chip that was picked (to highlight it), if any.
  final PromiseChoice? choice;

  /// Notify me at the promised time.
  final bool remindMe;

  /// Also prepare a WhatsApp/SMS message for the customer.
  final bool remindCustomer;

  /// Extra reminder 1 day before.
  final bool dayBefore;

  /// Extra reminder at 9 AM on the day.
  final bool morningOf;

  const PromiseDraft({
    this.promisedAt,
    this.choice,
    this.remindMe = true,
    this.remindCustomer = false,
    this.dayBefore = false,
    this.morningOf = false,
  });

  bool get hasPromise => promisedAt != null;

  /// True when saving this needs notification permission.
  bool get wantsReminders => hasPromise && (remindMe || remindCustomer);

  PromiseDraft copyWith({
    DateTime? Function()? promisedAt,
    PromiseChoice? Function()? choice,
    bool? remindMe,
    bool? remindCustomer,
    bool? dayBefore,
    bool? morningOf,
  }) {
    return PromiseDraft(
      promisedAt: promisedAt == null ? this.promisedAt : promisedAt(),
      choice: choice == null ? this.choice : choice(),
      remindMe: remindMe ?? this.remindMe,
      remindCustomer: remindCustomer ?? this.remindCustomer,
      dayBefore: dayBefore ?? this.dayBefore,
      morningOf: morningOf ?? this.morningOf,
    );
  }

  /// The promise to save. Only call when `hasPromise` is true.
  PaymentPromise toPromise({
    required int customerId,
    required int amountPaisa,
    required DateTime now,
  }) {
    final DateTime at = promisedAt!;
    return PaymentPromise(
      customerId: customerId,
      amountPaisa: amountPaisa,
      promisedAt: at,
      remindOwner: remindMe,
      remindCustomer: remindCustomer,
      preReminderOffsets: preReminderOffsetsFor(
        at,
        dayBefore: dayBefore,
        morningOf: morningOf,
      ),
      createdAt: now,
    );
  }
}
