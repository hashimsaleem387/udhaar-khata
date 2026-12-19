import '../data/reminder_repository.dart';
import '../models/customer.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
import 'reminder_sender.dart';

// Sending reminders, always through ReminderSender, and keeping proof
// of every one that was sent.

/// Opens WhatsApp/SMS with a reminder's message. Saves nothing; the
/// caller decides when it counts as sent. False if there is no phone or
/// the app could not be opened.
Future<bool> openReminder(Reminder reminder, Customer customer) async {
  final String? phone = customer.phone;
  if (phone == null) return false;
  return ReminderSender.forChannel(
    reminder.channel,
  ).send(phone: phone, message: reminder.renderedMessage);
}

/// Opens WhatsApp/SMS for a saved reminder and records what happened:
/// sent (proof), or failed.
Future<bool> sendSavedReminder(
  Reminder reminder,
  Customer customer, {
  ReminderChannel? channel,
}) async {
  final Reminder toSend = channel == null
      ? reminder
      : reminder.withChannel(channel);
  final bool opened = await openReminder(toSend, customer);
  final ReminderRepository repo = ReminderRepository.instance;
  if (opened) {
    await repo.markSent(toSend, toSend.channel);
  } else {
    await repo.markFailed(toSend);
  }
  return opened;
}

/// Sends a message written just now (not planned before), and saves it
/// as a sent reminder so it shows in History. False if it couldn't open.
Future<bool> sendNewMessage({
  required Customer customer,
  required String message,
  required ReminderChannel channel,
  int? templateId,
  ReminderKind kind = ReminderKind.manual,
}) async {
  final String? phone = customer.phone;
  if (phone == null) return false;
  final bool opened = await ReminderSender.forChannel(
    channel,
  ).send(phone: phone, message: message);
  if (!opened) return false;
  final DateTime now = DateTime.now();
  await ReminderRepository.instance.addManual(
    Reminder(
      customerId: customer.id!,
      scheduledAt: now,
      channel: channel,
      templateId: templateId,
      renderedMessage: message,
      kind: kind,
      status: ReminderStatus.sent,
      sentAt: now,
    ),
  );
  return true;
}
