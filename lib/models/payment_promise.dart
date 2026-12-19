import 'dart:convert';

/// What happened to a promise to pay.
enum PromiseStatus {
  /// Waiting: the promised time hasn't passed yet (plus grace days).
  pending,

  /// They paid the full promised amount in time.
  kept,

  /// They paid some, but not all, in time.
  partiallyKept,

  /// They paid nothing by the promised time + grace days.
  broken,

  /// A new date was set; a new promise replaces this one.
  rescheduled,

  /// You cancelled it.
  cancelled;

  /// The words shown on screen.
  String get label {
    switch (this) {
      case PromiseStatus.pending:
        return 'Pending';
      case PromiseStatus.kept:
        return 'Kept';
      case PromiseStatus.partiallyKept:
        return 'Partly kept';
      case PromiseStatus.broken:
        return 'Broken';
      case PromiseStatus.rescheduled:
        return 'Rescheduled';
      case PromiseStatus.cancelled:
        return 'Cancelled';
    }
  }

  /// True once the promise has an outcome (no longer pending).
  bool get isResolved => this != PromiseStatus.pending;
}

/// "Customer kab dega?": a customer's promise to pay an amount by a time.
class PaymentPromise {
  final int? id;
  final int customerId;

  /// The udhaar entry this promise was made with, if any.
  final int? entryId;

  /// How much they promised to pay, in paisa.
  final int amountPaisa;

  /// When they promised to pay (date and time).
  final DateTime promisedAt;

  final PromiseStatus status;

  /// How many times the date was moved. Moving it often lowers trust.
  final int rescheduleCount;

  /// Notify the shopkeeper at the promised time.
  final bool remindOwner;

  /// Prepare a WhatsApp/SMS message for the customer at that time.
  final bool remindCustomer;

  /// Extra reminders before the promised time, e.g. 1 day and 2 hours
  /// before. Saved as a list of minutes: [1440, 120].
  final List<Duration> preReminderOffsets;

  final DateTime createdAt;

  /// When the promise was kept, broken, etc. Null while pending.
  final DateTime? resolvedAt;

  const PaymentPromise({
    this.id,
    required this.customerId,
    this.entryId,
    required this.amountPaisa,
    required this.promisedAt,
    this.status = PromiseStatus.pending,
    this.rescheduleCount = 0,
    this.remindOwner = true,
    this.remindCustomer = false,
    this.preReminderOffsets = const [],
    required this.createdAt,
    this.resolvedAt,
  });

  /// A copy linked to the udhaar entry it was made with.
  PaymentPromise withEntryId(int entryId) {
    return PaymentPromise(
      id: id,
      customerId: customerId,
      entryId: entryId,
      amountPaisa: amountPaisa,
      promisedAt: promisedAt,
      status: status,
      rescheduleCount: rescheduleCount,
      remindOwner: remindOwner,
      remindCustomer: remindCustomer,
      preReminderOffsets: preReminderOffsets,
      createdAt: createdAt,
      resolvedAt: resolvedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'customer_id': customerId,
      'entry_id': entryId,
      'amount_paisa': amountPaisa,
      'promised_at': promisedAt.toIso8601String(),
      'status': status.name,
      'reschedule_count': rescheduleCount,
      'remind_owner': remindOwner ? 1 : 0,
      'remind_customer': remindCustomer ? 1 : 0,
      'pre_reminder_minutes': jsonEncode(
        preReminderOffsets.map((d) => d.inMinutes).toList(),
      ),
      'created_at': createdAt.toIso8601String(),
      'resolved_at': resolvedAt?.toIso8601String(),
    };
  }

  factory PaymentPromise.fromMap(Map<String, Object?> row) {
    final List<dynamic> minutes = jsonDecode(
      (row['pre_reminder_minutes'] as String?) ?? '[]',
    );
    final Object? resolved = row['resolved_at'];
    return PaymentPromise(
      id: row['id'] as int,
      customerId: row['customer_id'] as int,
      entryId: row['entry_id'] as int?,
      amountPaisa: row['amount_paisa'] as int,
      promisedAt: DateTime.parse(row['promised_at'] as String),
      status: PromiseStatus.values.byName(row['status'] as String),
      rescheduleCount: row['reschedule_count'] as int,
      remindOwner: row['remind_owner'] == 1,
      remindCustomer: row['remind_customer'] == 1,
      preReminderOffsets: [
        for (final m in minutes) Duration(minutes: m as int),
      ],
      createdAt: DateTime.parse(row['created_at'] as String),
      resolvedAt: resolved == null ? null : DateTime.parse(resolved as String),
    );
  }
}
