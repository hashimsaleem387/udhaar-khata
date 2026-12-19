import 'package:flutter/material.dart';

import '../core/utils/money_format.dart';
import '../models/customer.dart';
import '../services/contact_launcher.dart';
import '../services/settings_controller.dart';
import '../services/whatsapp_service.dart';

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
Future<void> sendWhatsAppReminder(
  BuildContext context,
  Customer customer,
) async {
  final String? message = _reminderOrNull(context, customer);
  if (message == null) return;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final bool opened = await WhatsAppService.openReminder(
    phone: customer.phone!,
    message: message,
  );
  if (!opened) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Could not open WhatsApp. Is it installed?'),
      ),
    );
  }
}

/// Opens the messaging app with the reminder already typed in.
Future<void> sendSmsReminder(BuildContext context, Customer customer) async {
  final String? message = _reminderOrNull(context, customer);
  if (message == null) return;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  if (!await ContactLauncher.sms(customer.phone!, message)) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open the messaging app.')),
    );
  }
}

/// The reminder text, or null (with a message on screen) when there is
/// no phone or nothing to remind about.
String? _reminderOrNull(BuildContext context, Customer customer) {
  if (customer.phone == null) {
    _say(context, '${customer.name} has no phone number.');
    return null;
  }
  if (!customer.owesMoney) {
    _say(context, '${customer.name} has no udhaar to remind about.');
    return null;
  }
  return WhatsAppService.reminderMessage(
    name: customer.name,
    balanceText: formatMoney(customer.balancePaisa),
    shopName: SettingsController.instance.settings.shopName,
  );
}

void _say(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
