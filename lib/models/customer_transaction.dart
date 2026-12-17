import '../core/utils/date_format.dart';

/// The two kinds of entry in the khata.
///
/// An `enum` is a fixed list of choices: a transaction can only be
/// `gave` or `got`, never a typo like "gve".
enum TransactionType {
  /// You gave goods/money on udhaar: the customer owes more.
  gave,

  /// The customer paid you: they owe less.
  got;

  /// The words shown on screen.
  String get label =>
      this == TransactionType.gave ? 'Udhaar given' : 'Payment received';
}

/// One line in a customer's khata: an udhaar given or a payment received.
///
/// Named `CustomerTransaction` (not just `Transaction`) because the
/// sqflite package already has its own class called `Transaction`.
class CustomerTransaction {
  /// Number the database gives this entry. Null until saved.
  final int? id;

  /// Which customer this entry belongs to (the customer's id).
  final int customerId;

  /// Udhaar given or payment received.
  final TransactionType type;

  /// Amount in whole rupees. Always more than 0: the `type` says
  /// whether it adds to or takes away from the balance.
  final int amount;

  /// The day it happened (no time).
  final DateTime date;

  /// Optional note, e.g. "Atta 10kg".
  final String? note;

  const CustomerTransaction({
    this.id,
    required this.customerId,
    required this.type,
    required this.amount,
    required this.date,
    this.note,
  });

  /// How this entry changes the balance:
  /// udhaar given adds (+500), payment received takes away (-500).
  int get signedAmount => type == TransactionType.gave ? amount : -amount;

  // ---- Converting to and from the database ----

  /// Turns this entry into a database row. `id` is left out: the
  /// database creates it.
  Map<String, Object?> toMap() {
    return {
      'customer_id': customerId,
      // `.name` gives the enum's name as text: 'gave' or 'got'.
      'type': type.name,
      'amount': amount,
      // Saved as "2026-12-17", so sorting by text = sorting by date.
      'date': toDateOnlyString(date),
      'note': note,
    };
  }

  /// Builds an entry from a database row.
  factory CustomerTransaction.fromMap(Map<String, Object?> row) {
    return CustomerTransaction(
      id: row['id'] as int,
      customerId: row['customer_id'] as int,
      // `byName('gave')` turns the text back into TransactionType.gave.
      type: TransactionType.values.byName(row['type'] as String),
      amount: row['amount'] as int,
      date: DateTime.parse(row['date'] as String),
      note: row['note'] as String?,
    );
  }
}
