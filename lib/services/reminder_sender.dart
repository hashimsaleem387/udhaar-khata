import '../models/reminder_channel.dart';
import 'contact_launcher.dart';
import 'whatsapp_service.dart';

/// The ONE way the app sends a reminder message.
///
/// Screens never open WhatsApp or SMS themselves; they ask
/// `ReminderSender.forChannel(...)`. So when fully automatic sending is
/// added later, only this file changes, not the screens.
///
/// Today both senders open another app with the message typed in, and
/// YOU press Send. Nothing is ever sent without you.
abstract class ReminderSender {
  const ReminderSender();

  ReminderChannel get channel;

  /// False for senders that are planned but not built yet.
  bool get isAvailable;

  /// True if the message reaches the customer without you pressing Send.
  bool get isAutomatic;

  /// Sends (or opens) the message. True if it worked.
  Future<bool> send({required String phone, required String message});

  /// The sender used for a channel today.
  static ReminderSender forChannel(ReminderChannel channel) {
    switch (channel) {
      case ReminderChannel.whatsapp:
        return const WhatsAppDeepLinkSender();
      case ReminderChannel.sms:
        return const SmsIntentSender();
    }
  }
}

/// Opens WhatsApp (a wa.me link) with the message ready.
class WhatsAppDeepLinkSender extends ReminderSender {
  const WhatsAppDeepLinkSender();

  @override
  ReminderChannel get channel => ReminderChannel.whatsapp;

  @override
  bool get isAvailable => true;

  @override
  bool get isAutomatic => false;

  @override
  Future<bool> send({required String phone, required String message}) =>
      WhatsAppService.openReminder(phone: phone, message: message);
}

/// Opens the phone's messaging app (an sms: link) with the message ready.
/// Needs no SMS permission, because the app never sends the SMS itself.
class SmsIntentSender extends ReminderSender {
  const SmsIntentSender();

  @override
  ReminderChannel get channel => ReminderChannel.sms;

  @override
  bool get isAvailable => true;

  @override
  bool get isAutomatic => false;

  @override
  Future<bool> send({required String phone, required String message}) =>
      ContactLauncher.sms(phone, message);
}

/// PLANNED, NOT BUILT: sends WhatsApp messages by itself through the
/// WhatsApp Business Cloud API (via a Firebase Cloud Function, using an
/// approved "utility" template). That costs money per message and needs
/// Meta business verification.
///
/// No API keys or passwords will ever be stored in the app: the cloud
/// function holds them.
class CloudWhatsAppSender extends ReminderSender {
  const CloudWhatsAppSender();

  @override
  ReminderChannel get channel => ReminderChannel.whatsapp;

  @override
  bool get isAvailable => false;

  @override
  bool get isAutomatic => true;

  @override
  Future<bool> send({required String phone, required String message}) =>
      throw UnsupportedError('Automatic WhatsApp sending is not set up yet.');
}

/// PLANNED, NOT BUILT: sends SMS by itself through a Pakistani SMS
/// gateway (paid). As above, the gateway's keys would live on a server,
/// never in the app.
class SmsGatewaySender extends ReminderSender {
  const SmsGatewaySender();

  @override
  ReminderChannel get channel => ReminderChannel.sms;

  @override
  bool get isAvailable => false;

  @override
  bool get isAutomatic => true;

  @override
  Future<bool> send({required String phone, required String message}) =>
      throw UnsupportedError('Automatic SMS sending is not set up yet.');
}
