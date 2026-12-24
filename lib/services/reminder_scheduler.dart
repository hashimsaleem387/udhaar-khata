import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../core/utils/safe_log.dart';
import '../data/auto_reminder_repository.dart';
import '../data/customer_repository.dart';
import '../data/data_changes.dart';
import '../data/promise_repository.dart';
import '../data/reminder_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/payment_promise.dart';
import '../models/reminder.dart';
import '../models/reminder_item.dart';
import 'notification_service.dart';
import 'settings_controller.dart';

/// Keeps the phone's planned notifications in step with the reminders
/// in the database.
///
/// The simple, safe way: every time something changes, remove all
/// planned notifications and plan the upcoming reminders again. There are
/// only a few at a time, so this is quick, and a cancelled or moved
/// promise can never leave an old notification behind.
class ReminderScheduler {
  ReminderScheduler._();

  static final ReminderScheduler instance = ReminderScheduler._();

  Timer? _debounce;
  bool _started = false;

  /// Starts listening for database changes (called once at app start).
  void start() {
    if (_started || !NotificationService.isSupported) return;
    _started = true;
    DataChanges.instance.addListener(_scheduleSoon);
  }

  /// Several changes in a row (e.g. a payment that also keeps a promise)
  /// cause only one re-plan, half a second later.
  void _scheduleSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), sync);
  }

  /// Plans the notifications for all upcoming reminders again.
  Future<void> sync() async {
    if (!NotificationService.isSupported) return;
    try {
      final DateTime now = DateTime.now();
      final ReminderRepository reminders = ReminderRepository.instance;
      await reminders.markPastAsDue(now);
      final List<Reminder> upcoming = await reminders.upcoming(now);

      final NotificationService notifications = NotificationService.instance;
      await notifications.cancelAllScheduled();
      await _scheduleDigest(now);
      for (final Reminder reminder in upcoming) {
        // Automatic reminders are announced together by the daily digest,
        // and bulk ones are sent from their own list: no notification
        // each (that would be a lot of notifications).
        if (reminder.isAutomatic || reminder.kind == ReminderKind.bulk) {
          continue;
        }
        final Customer? customer = await CustomerRepository.instance
            .getCustomer(reminder.customerId);
        if (customer == null) continue;
        final int? promiseId = reminder.promiseId;
        final PaymentPromise? promise = promiseId == null
            ? null
            : await PromiseRepository.instance.getPromise(promiseId);
        final ({String title, String body}) text = reminderText(
          customer: customer,
          promise: promise,
          at: reminder.scheduledAt,
          showAmounts:
              !SettingsController.instance.settings.hideAmountsByDefault,
        );
        await notifications.scheduleReminder(
          id: reminder.id!,
          at: reminder.scheduledAt,
          title: text.title,
          body: text.body,
          // Send buttons only make sense with a phone number and when
          // "Remind customer" was chosen.
          withSendButtons:
              customer.phone != null && (promise?.remindCustomer ?? true),
        );
      }
    } catch (error, stack) {
      logError('Could not plan reminders', error, stack);
    }
  }

  /// Plans the next daily digest ("Aaj 8 customers ko remind karna hai").
  /// Today's if its time hasn't come yet, otherwise tomorrow's. Nothing
  /// is planned when nobody needs a reminder that day.
  Future<void> _scheduleDigest(DateTime now) async {
    final AppSettings settings = SettingsController.instance.settings;
    final int minutes = settings.dailyDigestMinutes;
    DateTime at = DateTime(
      now.year,
      now.month,
      now.day,
      minutes ~/ 60,
      minutes % 60,
    );
    int count;
    int totalPaisa = 0;
    if (at.isAfter(now)) {
      // Today's reminders are already planned: count the "Due today" list.
      final List<ReminderItem> queue = await ReminderRepository.instance
          .dueQueue(at);
      final Map<int, int> owed = {
        for (final item in queue) item.customer.id!: item.customer.balancePaisa,
      };
      count = owed.length;
      for (final int paisa in owed.values) {
        totalPaisa += paisa;
      }
    } else {
      at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
      final ({int count, int totalPaisa}) preview = await AutoReminderRepository
          .instance
          .previewFor(at);
      count = preview.count;
      totalPaisa = preview.totalPaisa;
    }
    if (count == 0) return;
    final ({String title, String body}) text = digestText(
      count: count,
      totalPaisa: totalPaisa,
      showAmounts: !settings.hideAmountsByDefault,
    );
    await NotificationService.instance.scheduleDigest(
      at: at,
      title: text.title,
      body: text.body,
    );
  }
}

/// The words of the daily digest. The amount is left out when amounts
/// are hidden in the app (someone may see your screen).
@visibleForTesting
({String title, String body}) digestText({
  required int count,
  required int totalPaisa,
  required bool showAmounts,
}) {
  final String who = count == 1 ? '1 customer' : '$count customers';
  return (
    title: showAmounts
        ? 'Aaj $who ko remind karna hai · ${formatMoney(totalPaisa)} expected'
        : 'Aaj $who ko remind karna hai',
    body: 'Tap to open the list and send the reminders.',
  );
}

/// The words of a reminder notification.
///
/// When amounts are hidden in the app, the notification doesn't show the
/// amount either (someone may see your screen).
@visibleForTesting
({String title, String body}) reminderText({
  required Customer customer,
  required PaymentPromise? promise,
  required DateTime at,
  required bool showAmounts,
}) {
  if (promise == null) {
    return (
      title: 'Reminder: ${customer.name}',
      body: 'Time to send ${customer.name} a reminder.',
    );
  }
  final String amount = showAmounts
      ? ' ${formatMoney(promise.amountPaisa)}'
      : '';
  // "today", "tomorrow" or "on 22 Dec 2026", then the time.
  final DateTime promised = promise.promisedAt;
  final int daysAhead = daysBetween(at, promised);
  final String day = switch (daysAhead) {
    0 => 'today',
    1 => 'tomorrow',
    _ => 'on ${formatDate(promised)}',
  };
  return (
    title:
        '${customer.name} promised to pay$amount $day at ${formatTime(promised)}',
    body: promise.remindCustomer && customer.phone != null
        ? 'Tap "Send WhatsApp" or "Send SMS": the message is ready, you only press Send.'
        : 'Open the khata to check, or tap "Mark paid" when they pay.',
  );
}
