import 'customer.dart';
import 'reminder.dart';

/// A reminder together with its customer, so a list can show the name,
/// phone and balance without loading each customer separately.
class ReminderItem {
  final Reminder reminder;
  final Customer customer;

  const ReminderItem(this.reminder, this.customer);
}
