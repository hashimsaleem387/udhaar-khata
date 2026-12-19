import 'reminder_channel.dart';

/// One "bulk reminders" run: e.g. "Overdue only, 23 customers, WhatsApp".
/// Each message in it is a Reminder with this batch's id.
class ReminderBatch {
  final int? id;
  final DateTime createdAt;

  /// Which list the customers came from, e.g. "Overdue only".
  final String source;

  final ReminderChannel channel;

  /// How many customers were selected, and how many were sent so far.
  final int totalCount;
  final int sentCount;

  /// True once every message was sent or skipped.
  final bool isFinished;

  const ReminderBatch({
    this.id,
    required this.createdAt,
    required this.source,
    required this.channel,
    required this.totalCount,
    this.sentCount = 0,
    this.isFinished = false,
  });

  Map<String, Object?> toMap() {
    return {
      'created_at': createdAt.toIso8601String(),
      'source': source,
      'channel': channel.name,
      'total_count': totalCount,
      'sent_count': sentCount,
      'is_finished': isFinished ? 1 : 0,
    };
  }

  factory ReminderBatch.fromMap(Map<String, Object?> row) {
    return ReminderBatch(
      id: row['id'] as int,
      createdAt: DateTime.parse(row['created_at'] as String),
      source: row['source'] as String,
      channel: ReminderChannel.values.byName(row['channel'] as String),
      totalCount: row['total_count'] as int,
      sentCount: row['sent_count'] as int,
      isFinished: row['is_finished'] == 1,
    );
  }
}
