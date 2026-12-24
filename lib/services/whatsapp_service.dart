import 'package:url_launcher/url_launcher.dart';

import '../core/utils/pakistani_phone.dart';
import '../core/utils/safe_log.dart';

/// Opens WhatsApp with a reminder message already typed in.
///
/// It uses a "wa.me" link, e.g.
///   https://wa.me/923001234567?text=Assalam%20o%20Alaikum...
/// WhatsApp opens that customer's chat with the message ready;
/// the shopkeeper only presses Send. Nothing is sent automatically.
/// Screens don't call this directly: they use ReminderSender.
class WhatsAppService {
  WhatsAppService._();

  /// Builds the wa.me link, or null if the phone number is not valid.
  static Uri? reminderLink({required String phone, required String message}) {
    final String? number = PakistaniPhone.toInternational(phone);
    if (number == null) return null;
    // `encodeComponent` makes the text safe for a link:
    // spaces become %20, commas become %2C, and so on.
    return Uri.parse(
      'https://wa.me/$number?text=${Uri.encodeComponent(message)}',
    );
  }

  /// Opens WhatsApp. Returns true if it opened, false if it couldn't
  /// (bad number, or no app on the phone that can open the link).
  static Future<bool> openReminder({
    required String phone,
    required String message,
  }) async {
    final Uri? link = reminderLink(phone: phone, message: message);
    if (link == null) return false;
    try {
      // externalApplication = open in the WhatsApp app (or the browser
      // if WhatsApp isn't installed), not inside our own app.
      return await launchUrl(link, mode: LaunchMode.externalApplication);
    } catch (error, stack) {
      logError('Could not open WhatsApp', error, stack);
      return false;
    }
  }
}
