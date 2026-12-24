import 'package:workmanager/workmanager.dart';

import '../core/utils/safe_log.dart';
import '../data/auto_reminder_repository.dart';
import '../data/customer_repository.dart';
import '../data/promise_repository.dart';
import '../models/customer.dart';
import '../models/payment_promise.dart';
import 'notification_service.dart';
import 'reminder_scheduler.dart';

// Work that runs once a day even when the app is closed (Android's
// WorkManager decides the exact moment, to save battery):
// - check every pending promise (kept? broken?)
// - tell you about promises that were broken
// - plan today's automatic reminders
// - plan the upcoming reminder notifications again

/// The unique name of the daily job.
const String dailyCheckTask = 'udhaar_daily_promise_check';

/// Notification ids for "promise broken" messages start here, so they
/// never clash with reminder notifications (those use the reminder id).
const int brokenAlertIdBase = 1000000000;

/// Runs in the background, in its own copy of the app without screens.
/// `vm:entry-point` stops the compiler from removing it, because only
/// Android calls it.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      await runDailyCheck();
      return true;
    } catch (error, stack) {
      logError('Daily check failed', error, stack);
      return false; // WorkManager will try again later.
    }
  });
}

/// Checks promises and tells you about broken ones. Also used when the
/// app opens (with `notify: false`: you can see it on screen anyway).
Future<List<PaymentPromise>> runDailyCheck({bool notify = true}) async {
  final List<PaymentPromise> changed = await PromiseRepository.instance
      .evaluateAll();
  // Today's automatic reminders (before due, due date, overdue) go in
  // the "Due today" list; the daily digest tells you about them.
  await AutoReminderRepository.instance.planToday();
  if (notify) {
    for (final PaymentPromise promise in changed) {
      if (promise.status != PromiseStatus.broken) continue;
      final Customer? customer = await CustomerRepository.instance.getCustomer(
        promise.customerId,
      );
      if (customer == null) continue;
      await NotificationService.instance.showNow(
        id: brokenAlertIdBase + promise.id!,
        title: '${customer.name} did not pay as promised',
        body: 'The promise is marked as broken. Open the khata to follow up.',
        payload: 'customer:${customer.id}',
      );
    }
  }
  await ReminderScheduler.instance.sync();
  return changed;
}

/// Registers the daily job (Android only). Keeps an existing one, so
/// opening the app every day doesn't restart its timer.
Future<void> registerDailyCheck() async {
  if (!NotificationService.isSupported) return;
  try {
    await Workmanager().initialize(backgroundDispatcher);
    await Workmanager().registerPeriodicTask(
      dailyCheckTask,
      dailyCheckTask,
      frequency: const Duration(days: 1),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (error, stack) {
    logError('Could not register the daily check', error, stack);
  }
}
