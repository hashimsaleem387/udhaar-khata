import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/utils/safe_log.dart';
import '../data/customer_repository.dart';
import '../data/promise_repository.dart';
import '../data/reminder_repository.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/payment_promise.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
import '../screens/customer_detail_screen.dart';
import '../screens/due_today_screen.dart';
import '../screens/entry_form_screen.dart';
import '../widgets/app_lock_gate.dart';
import 'notification_service.dart';
import 'reminder_delivery.dart';

/// What happens when you tap a notification or one of its buttons:
/// - "Send WhatsApp" / "Send SMS": opens that app with the message
///   ready, and notes the reminder as sent (proof)
/// - "Mark paid": opens "Payment Mili" with the promised amount filled in
/// - "Snooze 1 day": the same reminder comes back tomorrow
/// - tapping the notification itself: opens the customer's khata
///
/// If the app lock is on, nothing happens until you unlock.
class NotificationRouter {
  NotificationRouter(this.navigatorKey);

  /// Lets us open screens without a BuildContext of our own.
  final GlobalKey<NavigatorState> navigatorKey;

  Future<void> handle(NotificationResponse response) async {
    try {
      await AppLockGate.waitUntilUnlocked();
      final String payload = response.payload ?? '';
      if (payload == NotificationService.digestPayload) {
        await _openDueToday();
        return;
      }
      final int? id = int.tryParse(payload.split(':').last);
      if (id == null) return;

      if (payload.startsWith('customer:')) {
        final Customer? customer = await CustomerRepository.instance
            .getCustomer(id);
        if (customer != null) await _openCustomer(customer);
        return;
      }

      final Reminder? reminder = await ReminderRepository.instance.getReminder(
        id,
      );
      if (reminder == null) return;
      final Customer? customer = await CustomerRepository.instance.getCustomer(
        reminder.customerId,
      );
      if (customer == null) return;

      switch (response.actionId) {
        case NotificationService.actionWhatsApp:
          await _send(reminder, customer, ReminderChannel.whatsapp);
        case NotificationService.actionSms:
          await _send(reminder, customer, ReminderChannel.sms);
        case NotificationService.actionPaid:
          await _markPaid(reminder, customer);
        case NotificationService.actionSnooze:
          await ReminderRepository.instance.snooze(
            reminder,
            const Duration(days: 1),
          );
          _say('Reminder for ${customer.name} moved to tomorrow');
        default:
          await _openCustomer(customer);
      }
    } catch (error, stack) {
      logError('Could not handle the notification', error, stack);
    }
  }

  Future<void> _send(
    Reminder reminder,
    Customer customer,
    ReminderChannel channel,
  ) async {
    if (customer.phone == null) {
      _say('${customer.name} has no phone number.');
      return;
    }
    // Opens the app through ReminderSender and keeps proof if it opened.
    if (!await sendSavedReminder(reminder, customer, channel: channel)) {
      _say('Could not open ${channel.label}.');
    }
  }

  /// The daily digest: open the "Due today" list.
  Future<void> _openDueToday() async {
    await navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (context) => const DueTodayScreen()),
    );
  }

  Future<void> _markPaid(Reminder reminder, Customer customer) async {
    final int? promiseId = reminder.promiseId;
    final PaymentPromise? promise = promiseId == null
        ? null
        : await PromiseRepository.instance.getPromise(promiseId);
    final NavigatorState? navigator = navigatorKey.currentState;
    if (navigator == null) return;
    await navigator.push(
      MaterialPageRoute<bool>(
        builder: (context) => EntryFormScreen(
          customer: customer,
          type: EntryType.paymentReceived,
          initialAmountPaisa: promise?.amountPaisa,
        ),
      ),
    );
  }

  Future<void> _openCustomer(Customer customer) async {
    await navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (context) => CustomerDetailScreen(customer: customer),
      ),
    );
  }

  void _say(String text) {
    final BuildContext? context = navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}
