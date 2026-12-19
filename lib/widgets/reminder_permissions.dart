import 'package:flutter/material.dart';

import '../services/notification_service.dart';
import 'confirm_dialog.dart';

/// Asked at most once per app run, so you aren't nagged on every save.
bool _askedExactAlarms = false;

/// Makes sure reminders can be shown, explaining each step first:
/// 1. "Notifications" (Android 13+): Android's own Allow/Don't allow.
/// 2. "Alarms & reminders" (exact time): opens the settings page, after
///    explaining why. If you say no, reminders still come, maybe a few
///    minutes late.
/// Never blocks saving: it only asks.
Future<void> ensureReminderPermissions(BuildContext context) async {
  if (!NotificationService.isSupported) return;
  final NotificationService service = NotificationService.instance;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

  if (!await service.notificationsAllowed()) {
    final bool allowed = await service.requestNotifications();
    if (!allowed) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Notifications are off, so no reminder will show. You can turn '
            'them on in Settings → Notifications.',
          ),
        ),
      );
      return;
    }
  }

  if (_askedExactAlarms || await service.exactAlarmsAllowed()) return;
  _askedExactAlarms = true;
  if (!context.mounted) return;
  final bool open = await showConfirmDialog(
    context,
    title: 'Remind you on time?',
    message:
        'To remind you at the exact minute (e.g. 7:00 PM), Android needs '
        'the "Alarms & reminders" permission for this app. Without it, '
        'reminders still come, but may be a few minutes late.\n\n'
        'Tap "Open settings" and switch it on.',
    confirmText: 'Open settings',
  );
  if (open) await service.openExactAlarmSettings();
}
