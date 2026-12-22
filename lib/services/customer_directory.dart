import '../core/utils/date_format.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/customer.dart';
import '../models/open_credit.dart';
import '../models/scores.dart';
import 'customer_status.dart';

// Search, filters and sorting for the Customers Directory.
// Pure functions: no database, no screens, easy to test.

/// The filter chips at the top of the directory.
enum CustomerFilter {
  all,
  hasDues,
  overdue,
  promiseToday,
  brokenPromise,
  cleared,
  highRisk,
  archived;

  String get label {
    switch (this) {
      case CustomerFilter.all:
        return 'All';
      case CustomerFilter.hasDues:
        return 'Has dues';
      case CustomerFilter.overdue:
        return 'Overdue';
      case CustomerFilter.promiseToday:
        return 'Promise today';
      case CustomerFilter.brokenPromise:
        return 'Broken promise';
      case CustomerFilter.cleared:
        return 'Cleared';
      case CustomerFilter.highRisk:
        return 'High risk';
      case CustomerFilter.archived:
        return 'Archived';
    }
  }
}

/// The orders the directory can be sorted in.
enum DirectorySort {
  highestDue,
  oldestDue,
  nameAZ,
  recentActivity,
  trustLowFirst;

  String get label {
    switch (this) {
      case DirectorySort.highestDue:
        return 'Highest due';
      case DirectorySort.oldestDue:
        return 'Oldest due';
      case DirectorySort.nameAZ:
        return 'Name (A to Z)';
      case DirectorySort.recentActivity:
        return 'Recent activity';
      case DirectorySort.trustLowFirst:
        return 'Trust score (low first)';
    }
  }
}

/// Everything the filters need besides the customers themselves.
class DirectoryContext {
  final DateTime now;
  final int graceDays;

  /// Customers whose latest promise was broken.
  final Set<int> brokenPromiseIds;

  /// Customers with a pending promise today.
  final Set<int> promiseTodayIds;

  /// Trust scores by customer id (may be empty while they load).
  final Map<int, TrustScore> trust;

  const DirectoryContext({
    required this.now,
    required this.graceDays,
    this.brokenPromiseIds = const {},
    this.promiseTodayIds = const {},
    this.trust = const {},
  });
}

/// Udhaar more than this many days past its due date counts as high risk.
const int highRiskOverdueDays = 30;

/// What a search turns into when it is used to add a new customer
/// ("Add 'Asif' as new customer"): numbers fill the phone box, anything
/// else fills the name box. Name words get a capital first letter.
///   "asif butt"     -> name "Asif Butt"
///   "0300 1234567"  -> phone "0300 1234567"
({String name, String phone}) newCustomerPrefill(String search) {
  final String text = search.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.isEmpty) return (name: '', phone: '');
  // Only digits, spaces, + and - (and at least one digit) = a phone.
  if (RegExp(r'^[0-9+\- ]+$').hasMatch(text) &&
      text.contains(RegExp('[0-9]'))) {
    return (name: '', phone: text);
  }
  final String name = text
      .split(' ')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');
  return (name: name, phone: '');
}

/// True if the search text matches the customer's name or phone.
///
/// - Capitals and extra spaces don't matter; part of a name works.
/// - Urdu names work too ("زاہد" finds "زاہد خان").
/// - 3 or more digits search the phone numbers in any style:
///   "0300", "300 123" and "92300" all find +923001234567.
bool matchesQuery(Customer customer, String query) {
  final String search = query.trim().toLowerCase();
  if (search.isEmpty) return true;
  if (customer.name.toLowerCase().contains(search)) return true;

  final String digits = search.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length < 3) return false;
  for (final String? phone in [customer.phone, customer.altPhone]) {
    if (phone == null) continue;
    // Compare with both "03001234567" and "923001234567".
    final String local = PakistaniPhone.display(
      phone,
    ).replaceAll(RegExp(r'[^0-9]'), '');
    final String international = PakistaniPhone.toInternational(phone) ?? '';
    if (local.contains(digits) || international.contains(digits)) return true;
  }
  return false;
}

/// "High risk" for now: owes money AND (broke their latest promise, is
/// over their credit limit, has udhaar more than 30 days overdue, or has
/// trust tier D or E).
bool isHighRisk(Customer customer, DirectoryContext context) {
  if (!customer.owesMoney) return false;
  if (context.brokenPromiseIds.contains(customer.id)) return true;
  if (customer.isOverLimit) return true;
  if (context.trust[customer.id]?.tier?.isRisky ?? false) return true;
  for (final OpenCredit credit in customer.openCredits) {
    if (daysBetween(credit.dueDate, context.now) > highRiskOverdueDays) {
      return true;
    }
  }
  return false;
}

/// True if the customer belongs under the chosen filter chip.
/// (Archived customers are loaded separately, so `archived` keeps all.)
bool matchesFilter(
  Customer customer,
  CustomerFilter filter,
  DirectoryContext context,
) {
  switch (filter) {
    case CustomerFilter.all:
    case CustomerFilter.archived:
      return true;
    case CustomerFilter.hasDues:
      return customer.owesMoney;
    case CustomerFilter.overdue:
      return overduePaisaOf(
            customer,
            context.now,
            graceDays: context.graceDays,
          ) >
          0;
    case CustomerFilter.promiseToday:
      return context.promiseTodayIds.contains(customer.id);
    case CustomerFilter.brokenPromise:
      return customer.owesMoney &&
          context.brokenPromiseIds.contains(customer.id);
    case CustomerFilter.cleared:
      return !customer.owesMoney;
    case CustomerFilter.highRisk:
      return isHighRisk(customer, context);
  }
}

/// The directory list: search, then filter, then sort.
/// The original list is not changed; a new list is returned.
List<Customer> directoryList(
  List<Customer> customers, {
  String query = '',
  CustomerFilter filter = CustomerFilter.all,
  DirectorySort sort = DirectorySort.highestDue,
  required DirectoryContext context,
}) {
  final List<Customer> result = customers
      .where((c) => matchesQuery(c, query))
      .where((c) => matchesFilter(c, filter, context))
      .toList();

  int byName(Customer a, Customer b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  /// Earlier dates first; customers without a date go last.
  int byDate(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }

  result.sort((a, b) {
    int order;
    switch (sort) {
      case DirectorySort.highestDue:
        order = b.balancePaisa.compareTo(a.balancePaisa);
      case DirectorySort.oldestDue:
        order = byDate(a.oldestUnpaidAt, b.oldestUnpaidAt);
      case DirectorySort.nameAZ:
        order = 0;
      case DirectorySort.recentActivity:
        // Newest first, so compare b with a; no activity goes last.
        order = a.lastActivityAt == null || b.lastActivityAt == null
            ? byDate(a.lastActivityAt, b.lastActivityAt)
            : b.lastActivityAt!.compareTo(a.lastActivityAt!);
      case DirectorySort.trustLowFirst:
        // Riskiest first. Not scored yet = 101, so they go last.
        order = (context.trust[a.id]?.score ?? 101).compareTo(
          context.trust[b.id]?.score ?? 101,
        );
    }
    // Same? Then A to Z, so the order never jumps around.
    return order != 0 ? order : byName(a, b);
  });
  return result;
}
