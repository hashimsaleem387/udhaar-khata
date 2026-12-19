import 'reminder_channel.dart';

/// Why a reminder was made.
enum ReminderKind {
  promise,
  dueDate,
  overdue,
  manual,
  bulk;

  /// The words shown on screen.
  String get label {
    switch (this) {
      case ReminderKind.promise:
        return 'Promise';
      case ReminderKind.dueDate:
        return 'Due date';
      case ReminderKind.overdue:
        return 'Overdue';
      case ReminderKind.manual:
        return 'Single';
      case ReminderKind.bulk:
        return 'Bulk';
    }
  }
}

/// Where a reminder is in its life.
enum ReminderStatus {
  /// Waiting for its time.
  scheduled,

  /// Its time has come; waiting for you to press Send.
  due,

  /// You opened WhatsApp/SMS with it.
  sent,

  /// You chose to skip it.
  skipped,

  /// WhatsApp/SMS could not be opened.
  failed,

  /// Not needed any more (e.g. the customer paid).
  cancelled;

  /// The words shown on screen.
  String get label {
    switch (this) {
      case ReminderStatus.scheduled:
        return 'Planned';
      case ReminderStatus.due:
        return 'To send';
      case ReminderStatus.sent:
        return 'Sent';
      case ReminderStatus.skipped:
        return 'Skipped';
      case ReminderStatus.failed:
        return 'Failed';
      case ReminderStatus.cancelled:
        return 'Cancelled';
    }
  }
}

/// One reminder message for one customer, planned or already sent.
class Reminder {
  final int? id;
  final int customerId;

  /// When it should be sent (or was planned for).
  final DateTime scheduledAt;

  final ReminderChannel channel;

  /// The template it was made from, if any.
  final int? templateId;

  /// The final message with the name, amount etc. filled in.
  final String renderedMessage;

  final ReminderKind kind;
  final ReminderStatus status;

  /// The bulk send this belongs to, if it was part of one.
  final int? bulkBatchId;

  /// The promise this reminder is for (kind = promise), if any.
  final int? promiseId;

  /// When you actually sent it.
  final DateTime? sentAt;

  /// For automatic reminders only: which rule made it, e.g.
  /// "overdue:2026-12-10:6" (due date, days overdue). The database lets
  /// each customer have a rule key only once, so the same reminder is
  /// never planned twice.
  final String? ruleKey;

  const Reminder({
    this.id,
    required this.customerId,
    required this.scheduledAt,
    required this.channel,
    this.templateId,
    required this.renderedMessage,
    required this.kind,
    this.status = ReminderStatus.scheduled,
    this.bulkBatchId,
    this.promiseId,
    this.sentAt,
    this.ruleKey,
  });

  /// Made by the automatic rules (before due, due date, overdue).
  bool get isAutomatic =>
      kind == ReminderKind.dueDate || kind == ReminderKind.overdue;

  /// Still waiting to be sent (not sent, skipped, failed or cancelled).
  bool get isOpen =>
      status == ReminderStatus.scheduled || status == ReminderStatus.due;

  /// The same reminder, to be sent another way (WhatsApp or SMS).
  Reminder withChannel(ReminderChannel newChannel) => Reminder(
    id: id,
    customerId: customerId,
    scheduledAt: scheduledAt,
    channel: newChannel,
    templateId: templateId,
    renderedMessage: renderedMessage,
    kind: kind,
    status: status,
    bulkBatchId: bulkBatchId,
    promiseId: promiseId,
    sentAt: sentAt,
    ruleKey: ruleKey,
  );

  Map<String, Object?> toMap() {
    return {
      'customer_id': customerId,
      'scheduled_at': scheduledAt.toIso8601String(),
      'channel': channel.name,
      'template_id': templateId,
      'rendered_message': renderedMessage,
      'kind': kind.name,
      'status': status.name,
      'bulk_batch_id': bulkBatchId,
      'promise_id': promiseId,
      'sent_at': sentAt?.toIso8601String(),
      'rule_key': ruleKey,
    };
  }

  factory Reminder.fromMap(Map<String, Object?> row) {
    final Object? sent = row['sent_at'];
    return Reminder(
      id: row['id'] as int,
      customerId: row['customer_id'] as int,
      scheduledAt: DateTime.parse(row['scheduled_at'] as String),
      channel: ReminderChannel.values.byName(row['channel'] as String),
      templateId: row['template_id'] as int?,
      renderedMessage: row['rendered_message'] as String,
      kind: ReminderKind.values.byName(row['kind'] as String),
      status: ReminderStatus.values.byName(row['status'] as String),
      bulkBatchId: row['bulk_batch_id'] as int?,
      promiseId: row['promise_id'] as int?,
      sentAt: sent == null ? null : DateTime.parse(sent as String),
      ruleKey: row['rule_key'] as String?,
    );
  }
}
