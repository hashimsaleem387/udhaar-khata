/// One line in the activity log: "what changed, when".
///
/// The log is append-only: rows are added but NEVER edited or deleted.
/// If a customer says "I never took Rs 2,000", the log shows when that
/// entry was made, edited or deleted, and what it said before.
class ActivityLogEntry {
  final int? id;
  final DateTime timestamp;

  /// What happened, e.g. 'entry.create' or 'customer.archive'.
  /// See ActivityAction for the full list.
  final String action;

  final int? customerId;
  final int? entryId;

  /// The data before and after the change, saved as JSON text.
  final String? oldValue;
  final String? newValue;

  const ActivityLogEntry({
    this.id,
    required this.timestamp,
    required this.action,
    this.customerId,
    this.entryId,
    this.oldValue,
    this.newValue,
  });

  Map<String, Object?> toMap() {
    return {
      'timestamp': timestamp.toIso8601String(),
      'action': action,
      'customer_id': customerId,
      'entry_id': entryId,
      'old_value': oldValue,
      'new_value': newValue,
    };
  }

  factory ActivityLogEntry.fromMap(Map<String, Object?> row) {
    return ActivityLogEntry(
      id: row['id'] as int,
      timestamp: DateTime.parse(row['timestamp'] as String),
      action: row['action'] as String,
      customerId: row['customer_id'] as int?,
      entryId: row['entry_id'] as int?,
      oldValue: row['old_value'] as String?,
      newValue: row['new_value'] as String?,
    );
  }
}

/// The action names used in the activity log, in one place so they
/// are always spelled the same way.
class ActivityAction {
  ActivityAction._();

  static const String customerCreate = 'customer.create';
  static const String customerUpdate = 'customer.update';
  static const String customerArchive = 'customer.archive';
  static const String customerUnarchive = 'customer.unarchive';
  static const String customerDelete = 'customer.delete';
  static const String entryCreate = 'entry.create';
  static const String entryEdit = 'entry.edit';
  static const String entryDelete = 'entry.delete';
  static const String entryRestore = 'entry.restore';
  static const String databaseUpgrade = 'database.upgrade';
  static const String promiseCreate = 'promise.create';
  static const String promiseReschedule = 'promise.reschedule';
  static const String promiseCancel = 'promise.cancel';
  static const String promiseResolve = 'promise.resolve';
  static const String reminderSent = 'reminder.sent';
  static const String backupRestore = 'backup.restore';
}
