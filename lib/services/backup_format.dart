import 'dart:convert';

import '../core/utils/date_format.dart';

// The backup file: every table as JSON, with a small header so a wrong or
// broken file is caught BEFORE anything on the phone is replaced.
//
// {
//   "format": "udhaar_khata_backup", "formatVersion": 1,
//   "schemaVersion": 5, "exportedAt": "2026-12-20T18:30:00.000",
//   "tables": { "customers": [ {...}, ... ], "ledger_entries": [...], ... }
// }

const String backupFormat = 'udhaar_khata_backup';
const int backupFormatVersion = 1;

/// Every table, in an order where each table comes after the tables it
/// points to. (Entries and promises point at each other; restore checks
/// those links itself.)
const List<String> backupTables = [
  'app_settings',
  'customers',
  'reminder_templates',
  'ledger_entries',
  'payment_promises',
  'reminder_batches',
  'reminders',
  'activity_log',
];

/// A backup file that can't be used, with a reason in plain words.
class BackupException implements Exception {
  final String message;

  const BackupException(this.message);

  @override
  String toString() => message;
}

/// What a checked backup contains (shown before restoring).
class BackupSummary {
  final DateTime? exportedAt;
  final int schemaVersion;
  final Map<String, List<Map<String, Object?>>> tables;

  const BackupSummary({
    required this.exportedAt,
    required this.schemaVersion,
    required this.tables,
  });

  int count(String table) => tables[table]?.length ?? 0;

  /// "Backup from 20 Dec 2026: 34 customers, 812 entries".
  String get description {
    final DateTime? at = exportedAt;
    return '${at == null ? 'Backup' : 'Backup from ${formatDateTime(at)}'}: '
        '${count('customers')} customers, '
        '${count('ledger_entries')} entries';
  }
}

/// Makes the backup JSON text.
String encodeBackup({
  required Map<String, List<Map<String, Object?>>> tables,
  required int schemaVersion,
  required DateTime exportedAt,
}) {
  return const JsonEncoder.withIndent(' ').convert({
    'format': backupFormat,
    'formatVersion': backupFormatVersion,
    'schemaVersion': schemaVersion,
    'exportedAt': exportedAt.toIso8601String(),
    'tables': {for (final String t in backupTables) t: tables[t] ?? const []},
  });
}

/// The text in a chosen file. A photo, PDF or other file that is no text
/// gets a clear reason.
String backupText(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw const BackupException(
      'This is not a backup file. Choose the file that ends in ".json".',
    );
  }
}

/// Reads and checks a backup file. Throws a BackupException with a plain
/// reason if anything is wrong; nothing is changed by this.
///
/// Checks: it is our file, it was not made by a NEWER app, every table
/// is a list of rows, ids are whole numbers and unique, and every link
/// (entry → customer, promise → customer...) points at a row that exists.
BackupSummary decodeBackup(String text, {required int currentSchemaVersion}) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const BackupException('This is not a backup file (not JSON).');
  }
  if (json is! Map<String, Object?> || json['format'] != backupFormat) {
    throw const BackupException('This is not an Udhaar Khata backup file.');
  }
  if (json['formatVersion'] != backupFormatVersion) {
    throw const BackupException('This backup was made by another version.');
  }
  final Object? schema = json['schemaVersion'];
  if (schema is! int || schema < 1) {
    throw const BackupException('The backup file is damaged (version).');
  }
  if (schema > currentSchemaVersion) {
    throw const BackupException(
      'This backup was made by a newer app. Update the app first.',
    );
  }
  final Object? rawTables = json['tables'];
  if (rawTables is! Map<String, Object?>) {
    throw const BackupException('The backup file is damaged (no tables).');
  }

  final Map<String, List<Map<String, Object?>>> tables = {};
  for (final String table in backupTables) {
    final Object rows = rawTables[table] ?? const <Object?>[];
    if (rows is! List<Object?>) {
      throw BackupException('The backup file is damaged ($table).');
    }
    tables[table] = [
      for (final Object? row in rows)
        if (row is Map<String, Object?> && row.values.every(_isPlainValue))
          row
        else
          throw BackupException('The backup file is damaged ($table row).'),
    ];
  }

  // Ids: whole numbers, no repeats.
  final Map<String, Set<int>> ids = {};
  for (final String table in backupTables) {
    if (table == 'app_settings') {
      for (final Map<String, Object?> row in tables[table]!) {
        if (row['key'] is! String) {
          throw const BackupException('The backup file is damaged (settings).');
        }
      }
      continue;
    }
    final Set<int> seen = {};
    for (final Map<String, Object?> row in tables[table]!) {
      final Object? id = row['id'];
      if (id is! int || !seen.add(id)) {
        throw BackupException('The backup file is damaged ($table ids).');
      }
    }
    ids[table] = seen;
  }

  // Links must point at rows that exist (null = no link).
  void checkLink(String table, String column, String target) {
    for (final Map<String, Object?> row in tables[table]!) {
      final Object? value = row[column];
      if (value == null) continue;
      if (value is! int || !ids[target]!.contains(value)) {
        throw BackupException(
          'The backup file is damaged: a $table row points to a missing '
          '${target.replaceAll('_', ' ')} row.',
        );
      }
    }
  }

  checkLink('ledger_entries', 'customer_id', 'customers');
  checkLink('ledger_entries', 'promise_id', 'payment_promises');
  checkLink('payment_promises', 'customer_id', 'customers');
  checkLink('payment_promises', 'entry_id', 'ledger_entries');
  checkLink('reminders', 'customer_id', 'customers');
  checkLink('reminders', 'promise_id', 'payment_promises');
  checkLink('reminders', 'template_id', 'reminder_templates');
  checkLink('reminders', 'bulk_batch_id', 'reminder_batches');

  final Object? at = json['exportedAt'];
  return BackupSummary(
    exportedAt: at is String ? DateTime.tryParse(at) : null,
    schemaVersion: schema,
    tables: tables,
  );
}

/// Only plain values can be in a database row.
bool _isPlainValue(Object? v) => v == null || v is num || v is String;

/// Time for the "make a backup" reminder? Only when it is switched on,
/// there is something to lose, and the last backup is old (or never).
bool backupReminderDue({
  required int reminderDays,
  required DateTime? lastBackupAt,
  required bool hasData,
  required DateTime now,
}) {
  if (reminderDays <= 0 || !hasData) return false;
  if (lastBackupAt == null) return true;
  return now.difference(lastBackupAt).inDays >= reminderDays;
}

/// "udhaar_khata_backup_2026-12-20.json"
String backupFileName(DateTime now) =>
    'udhaar_khata_backup_${toDateOnlyString(now)}.json';
