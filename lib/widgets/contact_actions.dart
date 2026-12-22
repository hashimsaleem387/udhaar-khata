import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../data/template_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_template.dart';
import '../services/contact_launcher.dart';
import '../services/reminder_delivery.dart';
import '../services/reminder_messages.dart';
import '../services/reminder_rules.dart';
import '../services/settings_controller.dart';

// Call / WhatsApp / SMS for one customer, with the same checks and
// messages everywhere (customer screen, swipe in the directory...).
// Each one opens another app; you press Call or Send yourself.

/// Opens the dialer with the customer's number.
Future<void> callCustomer(BuildContext context, Customer customer) async {
  final String? phone = customer.phone;
  if (phone == null) return _say(context, '${customer.name} has no phone.');
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  if (!await ContactLauncher.call(phone)) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open the phone dialer.')),
    );
  }
}

/// Opens WhatsApp with the reminder already typed in.
Future<void> sendWhatsAppReminder(BuildContext context, Customer customer) =>
    _sendReminder(context, customer, ReminderChannel.whatsapp);

/// Opens the messaging app with the reminder already typed in.
Future<void> sendSmsReminder(BuildContext context, Customer customer) =>
    _sendReminder(context, customer, ReminderChannel.sms);

/// Writes the reminder from the customer's template (their language;
/// friendly, or firmer when they are overdue), opens the app, and keeps
/// it in the reminder history as proof.
Future<void> _sendReminder(
  BuildContext context,
  Customer customer,
  ReminderChannel channel,
) async {
  if (customer.phone == null) {
    return _say(context, '${customer.name} has no phone number.');
  }
  if (!customer.owesMoney) {
    return _say(context, '${customer.name} has no udhaar to remind about.');
  }
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  try {
    final AppSettings settings = SettingsController.instance.settings;
    final DateTime now = DateTime.now();
    final ReminderTemplate? template = pickTemplate(
      await TemplateRepository.instance.getTemplates(),
      customer.messageLanguage,
      toneForToday(customer, settings, now),
    );
    final bool opened = await sendNewMessage(
      customer: customer,
      message: customerMessage(customer, settings, template, now),
      channel: channel,
      templateId: template?.id,
    );
    if (!opened) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not open ${channel.label}.')),
      );
    }
  } catch (error, stack) {
    logError('Could not send reminder', error, stack);
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not send. Please try again.')),
    );
  }
}

void _say(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
