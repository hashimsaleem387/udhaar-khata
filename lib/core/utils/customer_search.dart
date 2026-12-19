import '../../models/customer.dart';

/// The ways the home list can be ordered.
enum CustomerSort {
  /// Who owes the most comes first (the default).
  highestBalance,

  /// Alphabetical by name.
  nameAZ;

  /// The words shown in the sort menu.
  String get label => this == CustomerSort.highestBalance
      ? 'Highest balance first'
      : 'Name (A to Z)';
}

/// Returns the customers whose name contains `query`, in `sort` order.
///
/// - Capitals and extra spaces don't matter: "  ZAHID " finds "Zahid Khan".
/// - An empty query keeps every customer.
/// - The original list is not changed; a new list is returned.
List<Customer> searchAndSortCustomers(
  List<Customer> customers, {
  String query = '',
  CustomerSort sort = CustomerSort.highestBalance,
}) {
  final String search = query.trim().toLowerCase();

  // 1. Keep only the matching customers.
  //    `toList()` makes a new list, so sorting won't touch the original.
  final List<Customer> result = customers
      .where((c) => c.name.toLowerCase().contains(search))
      .toList();

  // 2. Sort. `compareTo` returns a negative number if `a` should come
  //    before `b`, a positive number if after, and 0 if they are equal.
  int byName(Customer a, Customer b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  result.sort((a, b) {
    if (sort == CustomerSort.highestBalance) {
      // b before a = biggest first.
      final int byBalance = b.balancePaisa.compareTo(a.balancePaisa);
      // Same balance? Then A to Z, so the order never jumps around.
      return byBalance != 0 ? byBalance : byName(a, b);
    }
    return byName(a, b);
  });

  return result;
}
