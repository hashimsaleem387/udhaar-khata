import 'dart:convert';

import '../core/utils/date_format.dart';
import 'message_language.dart';
import 'open_credit.dart';
import 'reminder_channel.dart';

/// One customer of the shop.
///
/// A "model" is a small class that only holds data. Using a class instead
/// of a Map means Dart checks the field names for us, so a typo like
/// `customer.nmae` is caught before the app even runs.
class Customer {
  /// The number the database gives this customer (1, 2, 3...).
  /// It is null for a new customer that has not been saved yet.
  final int? id;

  /// The customer's name, e.g. "Zahid Khan". Always required.
  final String name;

  /// Phone saved as "+923001234567" (see PakistaniPhone). Optional.
  final String? phone;

  /// A second phone number, saved the same way. Optional.
  final String? altPhone;

  final String? address;

  /// Your private notes about this customer.
  final String? notes;

  /// When the customer was added.
  final DateTime createdAt;

  /// Archived customers are hidden from the lists but NOT deleted,
  /// so their history is kept as proof.
  final bool isArchived;

  /// The most udhaar you want this customer to have. Null = no limit.
  final int? creditLimitPaisa;

  /// Days this customer gets to pay. Null = use the shop's default.
  final int? defaultDueDays;

  /// For salaried customers: they pay on this day of every month
  /// (e.g. 10 = the 10th). Null = not used.
  final int? fixedMonthlyDueDay;

  /// False = never send this customer automatic reminders.
  final bool remindersEnabled;

  final ReminderChannel preferredChannel;
  final MessageLanguage messageLanguage;

  /// Your own labels, e.g. ["neighbour", "salaried"].
  final List<String> tags;

  // ---- Cached numbers ----
  // These are worked out from the ledger and saved on the customer every
  // time an entry is saved, so the home list loads fast without adding up
  // every entry again. Only the repository writes them.

  /// How much this customer owes, in paisa.
  /// More than 0: they owe you. 0: settled. Less than 0: advance.
  final int balancePaisa;

  /// When the oldest udhaar that is still unpaid was given (FIFO).
  /// Null when nothing is unpaid.
  final DateTime? oldestUnpaidAt;

  /// The newest entry of any kind. Null if there are no entries.
  final DateTime? lastActivityAt;

  /// The newest payment. Null if they never paid.
  final DateTime? lastPaymentAt;

  /// The udhaar still unpaid (FIFO), oldest first, with due dates.
  final List<OpenCredit> openCredits;

  // ---- Sync details (filled in by the database) ----

  /// The id shared by both phones. Null until saved.
  final String? uid;

  /// Who added / last changed this customer (a Google account id), and
  /// when it was last changed. Null before sync existed.
  final String? createdBy;
  final String? updatedBy;
  final DateTime? updatedAt;

  const Customer({
    this.id,
    required this.name,
    this.phone,
    this.altPhone,
    this.address,
    this.notes,
    required this.createdAt,
    this.isArchived = false,
    this.creditLimitPaisa,
    this.defaultDueDays,
    this.fixedMonthlyDueDay,
    this.remindersEnabled = true,
    this.preferredChannel = ReminderChannel.whatsapp,
    this.messageLanguage = MessageLanguage.romanUrdu,
    this.tags = const [],
    this.balancePaisa = 0,
    this.oldestUnpaidAt,
    this.lastActivityAt,
    this.lastPaymentAt,
    this.openCredits = const [],
    this.uid,
    this.createdBy,
    this.updatedBy,
    this.updatedAt,
  });

  /// The earliest due date among the unpaid udhaar, or null if none.
  DateTime? get earliestDueDate {
    DateTime? earliest;
    for (final OpenCredit credit in openCredits) {
      if (earliest == null || credit.dueDate.isBefore(earliest)) {
        earliest = credit.dueDate;
      }
    }
    return earliest;
  }

  /// First letter of the name, shown in the round avatar.
  /// Returns "?" if the name is empty, so the app never crashes on it.
  String get initial {
    final String trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
  }

  /// Up to two letters for the avatar: "Zahid Khan" -> "ZK",
  /// "Ali" -> "A", "" -> "?". Works for Urdu names too.
  String get initials {
    // Letters only: "(Rickshaw Wala, Gali 4)" in brackets, numbers and
    // emoji are skipped, so "Ali Khan (Gali 4)" gives "AK", not "A4".
    final RegExp letter = RegExp(r"\p{L}", unicode: true);
    List<String> lettersOf(String text) => [
      for (final String w in text.trim().split(RegExp(r"\s+")))
        if (letter.firstMatch(w) case final RegExpMatch m) m[0]!,
    ];
    List<String> firsts = lettersOf(name.replaceAll(RegExp(r"\(.*?\)"), " "));
    if (firsts.isEmpty) firsts = lettersOf(name);
    if (firsts.isEmpty) return "?";
    if (firsts.length == 1) return firsts.first.toUpperCase();
    return (firsts.first + firsts.last).toUpperCase();
  }

  /// True when the customer owes nothing.
  bool get isSettled => balancePaisa == 0;

  /// True when the customer owes you money (shown in red).
  bool get owesMoney => balancePaisa > 0;

  /// True when the customer paid more than they owed.
  bool get hasAdvance => balancePaisa < 0;

  /// True when they owe more than their credit limit.
  bool get isOverLimit {
    final int? limit = creditLimitPaisa;
    return limit != null && balancePaisa > limit;
  }

  // ---- Converting to and from the database ----
  // The database only understands rows of "column name -> value", which
  // Dart calls a Map. These two methods are the only place we use Maps:
  // the rest of the app works with Customer objects.

  /// Turns this customer into a database row.
  /// Left out: `id` (the database makes it) and the cached numbers
  /// (only the repository writes those, after adding up the ledger).
  Map<String, Object?> toMap() {
    return {
      'name': name,
      'phone': phone,
      'alt_phone': altPhone,
      'address': address,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
      // SQLite has no true/false, so we save 1 or 0.
      'is_archived': isArchived ? 1 : 0,
      'credit_limit_paisa': creditLimitPaisa,
      'default_due_days': defaultDueDays,
      'fixed_monthly_due_day': fixedMonthlyDueDay,
      'reminders_enabled': remindersEnabled ? 1 : 0,
      // `.name` saves the enum as text: 'whatsapp', 'romanUrdu'...
      'preferred_channel': preferredChannel.name,
      'message_language': messageLanguage.name,
      // A list is saved as JSON text: ["neighbour","salaried"].
      'tags': jsonEncode(tags),
    };
  }

  /// Builds a Customer from a database row.
  factory Customer.fromMap(Map<String, Object?> row) {
    final String? tagsJson = row['tags'] as String?;
    final String? creditsJson = row['open_credits'] as String?;
    return Customer(
      id: row['id'] as int,
      name: row['name'] as String,
      phone: row['phone'] as String?,
      altPhone: row['alt_phone'] as String?,
      address: row['address'] as String?,
      notes: row['notes'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      isArchived: row['is_archived'] == 1,
      creditLimitPaisa: row['credit_limit_paisa'] as int?,
      defaultDueDays: row['default_due_days'] as int?,
      fixedMonthlyDueDay: row['fixed_monthly_due_day'] as int?,
      // A missing value counts as "on".
      remindersEnabled: row['reminders_enabled'] != 0,
      preferredChannel: ReminderChannel.values.byName(
        (row['preferred_channel'] as String?) ?? 'whatsapp',
      ),
      messageLanguage: MessageLanguage.values.byName(
        (row['message_language'] as String?) ?? 'romanUrdu',
      ),
      tags: tagsJson == null
          ? const []
          : List<String>.from(jsonDecode(tagsJson) as List),
      balancePaisa: (row['balance_paisa'] as int?) ?? 0,
      oldestUnpaidAt: parseDateOrNull(row['oldest_unpaid_at']),
      lastActivityAt: parseDateOrNull(row['last_activity_at']),
      lastPaymentAt: parseDateOrNull(row['last_payment_at']),
      openCredits: creditsJson == null
          ? const []
          : [
              for (final Object? item in jsonDecode(creditsJson) as List)
                OpenCredit.fromJson(item as Map<String, dynamic>),
            ],
      uid: row['uid'] as String?,
      createdBy: row['created_by'] as String?,
      updatedBy: row['updated_by'] as String?,
      updatedAt: parseDateOrNull(row['updated_at']),
    );
  }

  /// A copy with some details changed, e.g. after editing the form.
  /// The id, createdAt and cached numbers always stay the same.
  ///
  /// Nullable fields are passed with a small function, `() => value`,
  /// so we can tell "set it to null" apart from "leave it as it is".
  Customer copyWith({
    String? name,
    String? Function()? phone,
    String? Function()? altPhone,
    String? Function()? address,
    String? Function()? notes,
    bool? isArchived,
    int? Function()? creditLimitPaisa,
    int? Function()? defaultDueDays,
    int? Function()? fixedMonthlyDueDay,
    bool? remindersEnabled,
    ReminderChannel? preferredChannel,
    MessageLanguage? messageLanguage,
    List<String>? tags,
  }) {
    return Customer(
      id: id,
      name: name ?? this.name,
      phone: phone == null ? this.phone : phone(),
      altPhone: altPhone == null ? this.altPhone : altPhone(),
      address: address == null ? this.address : address(),
      notes: notes == null ? this.notes : notes(),
      createdAt: createdAt,
      isArchived: isArchived ?? this.isArchived,
      creditLimitPaisa: creditLimitPaisa == null
          ? this.creditLimitPaisa
          : creditLimitPaisa(),
      defaultDueDays: defaultDueDays == null
          ? this.defaultDueDays
          : defaultDueDays(),
      fixedMonthlyDueDay: fixedMonthlyDueDay == null
          ? this.fixedMonthlyDueDay
          : fixedMonthlyDueDay(),
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      preferredChannel: preferredChannel ?? this.preferredChannel,
      messageLanguage: messageLanguage ?? this.messageLanguage,
      tags: tags ?? this.tags,
      balancePaisa: balancePaisa,
      oldestUnpaidAt: oldestUnpaidAt,
      lastActivityAt: lastActivityAt,
      lastPaymentAt: lastPaymentAt,
      openCredits: openCredits,
      uid: uid,
      createdBy: createdBy,
      updatedBy: updatedBy,
      updatedAt: updatedAt,
    );
  }
}
