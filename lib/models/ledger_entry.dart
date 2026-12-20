import '../core/utils/date_format.dart';
import 'entry_item.dart';

/// The kinds of entry in the khata.
///
/// An `enum` is a fixed list of choices: an entry can only be one of
/// these, never a typo like "credtGiven".
enum EntryType {
  /// "Udhaar Diya": you gave goods/money on credit. They owe MORE.
  creditGiven,

  /// "Payment Mili": the customer paid you. They owe LESS.
  paymentReceived,

  /// "Settle as bad debt": you give up on this money. They owe less,
  /// and analytics counts it as a loss.
  writeOff,

  /// A correction. Its amount can be + (they owe more) or - (they owe
  /// less), e.g. to fix an old mistake without editing history.
  adjustment;

  /// The words shown on screen.
  String get label {
    switch (this) {
      case EntryType.creditGiven:
        return 'Udhaar given';
      case EntryType.paymentReceived:
        return 'Payment received';
      case EntryType.writeOff:
        return 'Written off';
      case EntryType.adjustment:
        return 'Adjustment';
    }
  }
}

/// One line in a customer's khata.
class LedgerEntry {
  /// Number the database gives this entry. Null until saved.
  final int? id;

  /// Which customer this entry belongs to (the customer's id).
  final int customerId;

  final EntryType type;

  /// Amount in PAISA (Rs 1 = 100).
  /// Always more than 0, except an adjustment, which can be negative.
  final int amountPaisa;

  /// Optional note, e.g. "Atta 10kg".
  final String? note;

  /// When it happened (date and time).
  final DateTime createdAt;

  /// When this udhaar should be paid back (a day, no time).
  /// Only used for udhaar given; null for payments.
  final DateTime? dueDate;

  /// The payment promise this entry is linked to, if any.
  final int? promiseId;

  /// Deleted entries are only HIDDEN ("soft delete"), so a mistake can be
  /// undone and there is proof if a customer disputes an amount.
  final bool isDeleted;

  /// When the entry was last edited, and why. Null if never edited.
  final DateTime? editedAt;
  final String? editReason;

  /// The things bought, for an itemized udhaar ("Ghee 2kg  Rs 1,200").
  /// Empty for a simple "total only" entry.
  final List<EntryItem> items;

  // ---- Sync details (filled in by the database, never typed) ----

  /// The id shared by both phones. Null until saved.
  final String? uid;

  /// Who added / last changed it (a Google account id), and when it
  /// was last changed. Null for entries made before sync existed.
  final String? createdBy;
  final String? updatedBy;
  final DateTime? updatedAt;

  const LedgerEntry({
    this.id,
    required this.customerId,
    required this.type,
    required this.amountPaisa,
    this.note,
    required this.createdAt,
    this.dueDate,
    this.promiseId,
    this.isDeleted = false,
    this.editedAt,
    this.editReason,
    this.items = const [],
    this.uid,
    this.createdBy,
    this.updatedBy,
    this.updatedAt,
  });

  /// True when the entry has a list of items.
  bool get isItemized => items.isNotEmpty;

  /// How this entry changes the balance, in paisa:
  /// udhaar adds (+500), payments and write-offs take away (-500),
  /// an adjustment keeps its own sign.
  int get signedAmountPaisa {
    switch (type) {
      case EntryType.creditGiven:
      case EntryType.adjustment:
        return amountPaisa;
      case EntryType.paymentReceived:
      case EntryType.writeOff:
        return -amountPaisa;
    }
  }

  /// True if this entry makes the customer owe more.
  bool get increasesDue => signedAmountPaisa > 0;

  // ---- Converting to and from the database ----

  /// Turns this entry into a database row. `id` is left out: the
  /// database creates it.
  Map<String, Object?> toMap() {
    return {
      'customer_id': customerId,
      // `.name` gives the enum's name as text, e.g. 'creditGiven'.
      'type': type.name,
      'amount_paisa': amountPaisa,
      'note': note,
      'created_at': createdAt.toIso8601String(),
      // Due dates are days, saved as "2026-12-17".
      'due_date': dueDate == null ? null : toDateOnlyString(dueDate!),
      'promise_id': promiseId,
      'is_deleted': isDeleted ? 1 : 0,
      'edited_at': editedAt?.toIso8601String(),
      'edit_reason': editReason,
      'items': EntryItem.encodeList(items),
    };
  }

  /// Builds an entry from a database row.
  factory LedgerEntry.fromMap(Map<String, Object?> row) {
    return LedgerEntry(
      id: row['id'] as int,
      customerId: row['customer_id'] as int,
      // `byName('creditGiven')` turns the text back into the enum.
      type: EntryType.values.byName(row['type'] as String),
      amountPaisa: row['amount_paisa'] as int,
      note: row['note'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      dueDate: parseDateOrNull(row['due_date']),
      promiseId: row['promise_id'] as int?,
      isDeleted: row['is_deleted'] == 1,
      editedAt: parseDateOrNull(row['edited_at']),
      editReason: row['edit_reason'] as String?,
      items: EntryItem.decodeList(row['items']),
      uid: row['uid'] as String?,
      createdBy: row['created_by'] as String?,
      updatedBy: row['updated_by'] as String?,
      updatedAt: parseDateOrNull(row['updated_at']),
    );
  }

  /// A copy with some fields changed (used when editing an entry).
  /// Nullable fields take a small function so they can be set to null.
  /// The same entry with the id the database gave it (e.g. for Undo
  /// right after saving).
  LedgerEntry withId(int newId) => LedgerEntry(
    id: newId,
    customerId: customerId,
    type: type,
    amountPaisa: amountPaisa,
    note: note,
    createdAt: createdAt,
    dueDate: dueDate,
    promiseId: promiseId,
    isDeleted: isDeleted,
    editedAt: editedAt,
    editReason: editReason,
    items: items,
    uid: uid,
    createdBy: createdBy,
    updatedBy: updatedBy,
    updatedAt: updatedAt,
  );

  LedgerEntry copyWith({
    EntryType? type,
    int? amountPaisa,
    String? Function()? note,
    DateTime? createdAt,
    DateTime? Function()? dueDate,
    int? Function()? promiseId,
    bool? isDeleted,
    DateTime? Function()? editedAt,
    String? Function()? editReason,
    List<EntryItem>? items,
  }) {
    return LedgerEntry(
      id: id,
      customerId: customerId,
      type: type ?? this.type,
      amountPaisa: amountPaisa ?? this.amountPaisa,
      note: note == null ? this.note : note(),
      createdAt: createdAt ?? this.createdAt,
      dueDate: dueDate == null ? this.dueDate : dueDate(),
      promiseId: promiseId == null ? this.promiseId : promiseId(),
      isDeleted: isDeleted ?? this.isDeleted,
      editedAt: editedAt == null ? this.editedAt : editedAt(),
      editReason: editReason == null ? this.editReason : editReason(),
      items: items ?? this.items,
      uid: uid,
      createdBy: createdBy,
      updatedBy: updatedBy,
      updatedAt: updatedAt,
    );
  }
}
