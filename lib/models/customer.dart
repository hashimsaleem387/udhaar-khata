/// One customer of the shop.
///
/// A "model" is a small class that only holds data. Using a class instead
/// of a Map means Dart checks the field names for us, so a typo like
/// `customer.nmae` is caught before the app even runs.
class Customer {
  /// A unique id, so two customers with the same name don't get mixed up.
  final String id;

  /// The customer's name, e.g. "Zahid Khan". Always required.
  final String name;

  /// Phone number in Pakistani format, e.g. "0300-1234567".
  /// The `?` means it can be empty (null), because phone is optional.
  final String? phone;

  /// How much this customer owes, in rupees.
  ///
  /// TEMPORARY: in Milestone 4 this field is removed and the balance is
  /// calculated from the customer's transactions instead.
  final int balance;

  const Customer({
    required this.id,
    required this.name,
    this.phone,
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
}
