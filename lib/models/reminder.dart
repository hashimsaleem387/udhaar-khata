import 'reminder_channel.dart';

/// Why a reminder was made.
enum ReminderKind { promise, dueDate, overdue, manual, bulk }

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
  cancelled,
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
  });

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
    );
  }
}
