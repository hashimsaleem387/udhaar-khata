import 'app_settings.dart';
import 'customer.dart';
import 'ledger_entry.dart';
import 'payment_promise.dart';

/// Everything Analytics needs, read from the database in one go. It only
/// holds plain data, so it can be sent to a background isolate with
/// compute() and the screen never freezes while numbers are added up.
class AnalyticsInput {
  /// Customers that are not archived.
  final List<Customer> customers;

  /// Each customer's entries (deleted ones left out), by customer id.
  final Map<int, List<LedgerEntry>> entries;

  /// Each customer's promises, by customer id.
  final Map<int, List<PaymentPromise>> promises;

  final AppSettings settings;
  final DateTime now;

  const AnalyticsInput({
    required this.customers,
    required this.entries,
    required this.promises,
    required this.settings,
    required this.now,
  });

  List<LedgerEntry> entriesOf(int customerId) =>
      entries[customerId] ?? const [];

  List<PaymentPromise> promisesOf(int customerId) =>
      promises[customerId] ?? const [];
}
