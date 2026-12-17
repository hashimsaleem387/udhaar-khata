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

  /// Phone number in Pakistani format, e.g. "0300-1234567".
  /// The `?` means it can be empty (null), because phone is optional.
  final String? phone;

  /// When the customer was added.
  final DateTime createdAt;

  /// How much this customer owes, in rupees.
  ///
  /// This is NOT saved in the database. It is calculated when the
  /// customers are loaded: all "udhaar given" minus all "payment received".
  ///
  /// - more than 0: the customer owes you (udhaar)
  /// - 0: settled
  /// - less than 0: the customer paid extra (advance), you owe them
  final int balance;

  const Customer({
    this.id,
    required this.name,
    this.phone,
    required this.createdAt,
    this.balance = 0,
  });

  /// First letter of the name, shown in the round avatar.
  /// Returns "?" if the name is empty, so the app never crashes on it.
  String get initial {
    final String trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
  }

  /// True when the customer owes nothing.
  bool get isSettled => balance == 0;

  /// True when the customer owes you money (shown in red).
  bool get owesMoney => balance > 0;

  /// True when the customer paid more than they owed.
  bool get hasAdvance => balance < 0;

  // ---- Converting to and from the database ----
  // The database only understands rows of "column name -> value", which
  // Dart calls a Map. These two methods are the only place we use Maps:
  // the rest of the app works with Customer objects.

  /// Turns this customer into a database row.
  /// `id` and `balance` are left out: the database creates the id itself,
  /// and the balance is never stored.
  Map<String, Object?> toMap() {
    return {
      'name': name,
      'phone': phone,
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Builds a Customer from a database row.
  factory Customer.fromMap(Map<String, Object?> row) {
    return Customer(
      id: row['id'] as int,
      name: row['name'] as String,
      phone: row['phone'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      // `balance` only exists when the query calculated it; otherwise 0.
      balance: (row['balance'] as int?) ?? 0,
    );
  }
}
