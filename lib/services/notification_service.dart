import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import '../core/utils/safe_log.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Shows and schedules notifications on THIS phone (for the shopkeeper).
///
/// Only on Android; on the web every method quietly does nothing, so the
/// web version still runs.
///
/// Permissions:
/// - "Notifications" (Android 13+) must be allowed, or nothing shows.
/// - "Alarms & reminders" lets a reminder come at the exact minute.
///   Without it we still schedule, but Android may deliver it a few
///   minutes late (inexact). We never use USE_EXACT_ALARM.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _ready = false;

  /// Action ids on the reminder notification.
  static const String actionWhatsApp = 'whatsapp';
  static const String actionSms = 'sms';
  static const String actionPaid = 'paid';
  static const String actionSnooze = 'snooze';

  /// Notifications run only on Android phones.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Called when you tap a notification or one of its buttons while the
  /// app is running (set by main.dart).
  void Function(NotificationResponse response)? onResponse;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// Sets up the time zone (Asia/Karachi on a Pakistani phone) and the
  /// plugin. Safe to call more than once.
  Future<void> init() async {
    if (!isSupported || _ready) return;
    tz_data.initializeTimeZones();
    try {
      final TimezoneInfo zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (error, stack) {
      logError('Time zone (using Asia/Karachi)', error, stack);
      tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (response) =>
          onResponse?.call(response),
    );
    _ready = true;
  }

  /// If the app was OPENED by tapping a notification, what was tapped.
  Future<NotificationResponse?> launchResponse() async {
    if (!isSupported) return null;
    await init();
    final NotificationAppLaunchDetails? details = await _plugin
        .getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return details.notificationResponse;
  }

  // ---- Permissions ----

  Future<bool> notificationsAllowed() async {
    if (!isSupported) return false;
    await init();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  /// Shows Android's "Allow notifications?" question (Android 13+).
  Future<bool> requestNotifications() async {
    if (!isSupported) return false;
    await init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  Future<bool> exactAlarmsAllowed() async {
    if (!isSupported) return false;
    await init();
    return await _android?.canScheduleExactNotifications() ?? false;
  }

  /// Opens the "Alarms & reminders" settings page for this app.
  Future<void> openExactAlarmSettings() async {
    if (!isSupported) return;
    await init();
    await _android?.requestExactAlarmsPermission();
  }

  // ---- Showing and scheduling ----

  /// Reminder notifications: high importance, and the content is hidden
  /// on the lock screen (it may contain names and amounts).
  static AndroidNotificationDetails _reminderDetails({
    required bool withSendButtons,
  }) {
    return AndroidNotificationDetails(
      'promise_reminders',
      'Promise reminders',
      channelDescription:
          'When a customer promised to pay, with buttons to send them a '
          'WhatsApp or SMS reminder.',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.private,
      category: AndroidNotificationCategory.reminder,
      actions: [
        if (withSendButtons) ...const [
          AndroidNotificationAction(
            actionWhatsApp,
            'Send WhatsApp',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            actionSms,
            'Send SMS',
            showsUserInterface: true,
          ),
        ],
        const AndroidNotificationAction(
          actionPaid,
          'Mark paid',
          showsUserInterface: true,
        ),
        const AndroidNotificationAction(
          actionSnooze,
          'Snooze 1 day',
          showsUserInterface: true,
        ),
      ],
    );
  }

  /// Plans one reminder notification. `id` is the reminder's own id, so
  /// the same reminder always has the same notification (easy to cancel
  /// or update).
  Future<void> scheduleReminder({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required bool withSendButtons,
  }) async {
    if (!isSupported) return;
    await init();
    final bool exact = await exactAlarmsAllowed();
    await _plugin.zonedSchedule(
      id: id,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: NotificationDetails(
        android: _reminderDetails(withSendButtons: withSendButtons),
      ),
      // Exact when allowed; otherwise Android may delay it a little.
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
      payload: 'reminder:$id',
    );
  }

  /// The daily digest has one fixed id (reminder ids are much smaller),
  /// so planning it again replaces the old one.
  static const int digestId = 2000000000;

  /// Tapping the digest opens the "Due today" list.
  static const String digestPayload = 'digest';

  /// Plans the daily "who to remind today" notification.
  Future<void> scheduleDigest({
    required DateTime at,
    required String title,
    required String body,
  }) async {
    if (!isSupported) return;
    await init();
    final bool exact = await exactAlarmsAllowed();
    await _plugin.zonedSchedule(
      id: digestId,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_digest',
          'Daily reminder list',
          channelDescription: 'Once a day: how many customers to remind today.',
          visibility: NotificationVisibility.private,
        ),
      ),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
      payload: digestPayload,
    );
  }

  /// Removes every planned (not yet shown) notification.
  Future<void> cancelAllScheduled() async {
    if (!isSupported) return;
    await init();
    await _plugin.cancelAllPendingNotifications();
  }

  /// Removes planned notifications AND the ones on the screen (they
  /// belong to a khata that is now closed).
  Future<void> cancelEverything() async {
    if (!isSupported) return;
    try {
      await init();
      await _plugin.cancelAll();
    } catch (error, stack) {
      logError('Could not clear notifications', error, stack);
    }
  }

  /// Shows a notification right now (e.g. "Zahid's promise was broken").
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!isSupported) return;
    await init();
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'promise_updates',
          'Promise updates',
          channelDescription: 'When a promise to pay is kept or broken.',
          visibility: NotificationVisibility.private,
        ),
      ),
    );
  }
}
