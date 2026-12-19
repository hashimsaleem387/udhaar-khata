import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/utils/pakistani_phone.dart';

/// Opens WhatsApp with a reminder message already typed in.
///
/// It uses a "wa.me" link, e.g.
///   https://wa.me/923001234567?text=Assalam%20o%20Alaikum...
/// WhatsApp opens that customer's chat with the message ready;
/// the shopkeeper only presses Send. Nothing is sent automatically.
class WhatsAppService {
  WhatsAppService._();

  /// The reminder text for one customer.
  /// `balanceText` is the amount already written as text, e.g. "Rs 12,400".
  /// `shopName` comes from Settings (e.g. "Kohasar Mart").
  /// (The Reminders Center will replace this with editable templates.)
  static String reminderMessage({
    required String name,
    required String balanceText,
    required String shopName,
  }) {
    return 'Assalam o Alaikum $name, your udhaar balance at $shopName '
        'is $balanceText. Shukriya!';
  }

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
    } catch (error) {
      debugPrint('Could not open WhatsApp: $error');
      return false;
    }
  }
}
