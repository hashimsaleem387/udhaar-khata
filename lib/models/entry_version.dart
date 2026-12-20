import 'dart:convert';

import '../core/utils/date_format.dart';
import 'entry_item.dart';
import 'ledger_entry.dart';

/// One saved version of an entry. Every add, edit, delete or restore
/// makes a NEW version; old versions are never changed. The newest one
/// is what the khata shows; the others are the entry's history.
class EntryVersion {
  final String versionUid;
  final String entryUid;
  final String customerUid;

  /// Google account id of who made this version (null = made on this
  /// phone before sync was set up).
  final String? authorUid;

  /// When this version was made.
  final DateTime at;

  /// The entry's fields in this version (column name -> value).
  final Map<String, Object?> data;

  final String? prevVersionUid;

  const EntryVersion({
    required this.versionUid,
    required this.entryUid,
    required this.customerUid,
    required this.authorUid,
    required this.at,
    required this.data,
    this.prevVersionUid,
  });

  factory EntryVersion.fromRow(Map<String, Object?> row) => EntryVersion(
    versionUid: row['version_uid'] as String,
    entryUid: row['entry_uid'] as String,
    customerUid: row['customer_uid'] as String,
    authorUid: row['author_uid'] as String?,
    at: DateTime.parse(row['at'] as String),
    data: Map<String, Object?>.from(
      jsonDecode(row['data'] as String) as Map,
    ),
    prevVersionUid: row['prev_version_uid'] as String?,
  );

  EntryType get type =>
      EntryType.values.asNameMap()[data['type']] ?? EntryType.creditGiven;
  int get amountPaisa => (data['amount_paisa'] as num?)?.toInt() ?? 0;
  String? get note => data['note'] as String?;
  bool get isDeleted => data['is_deleted'] == 1;
  DateTime? get createdAt => parseDateOrNull(data['created_at']);
  DateTime? get dueDate => parseDateOrNull(data['due_date']);
  String? get editReason => data['edit_reason'] as String?;
  List<EntryItem> get items => EntryItem.decodeList(data['items']);
}
