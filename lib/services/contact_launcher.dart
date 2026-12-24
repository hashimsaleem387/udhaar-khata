import 'package:url_launcher/url_launcher.dart';

import '../core/utils/pakistani_phone.dart';
import '../core/utils/safe_log.dart';

/// Opens the phone's own apps to contact a customer:
/// - Call: the dialer with the number filled in (you press Call).
/// - SMS: the messaging app with the number AND the message filled in
///   (you press Send).
///
/// The app itself never calls or sends an SMS, so it needs no call or
/// SMS permission (Google Play only allows those for dialer/SMS apps).
class ContactLauncher {
  ContactLauncher._();

  /// "tel:+923001234567", or null if the number is not valid.
  static Uri? callLink(String phone) {
    final String? number = PakistaniPhone.normalize(phone);
    return number == null ? null : Uri.parse('tel:$number');
  }

  /// "sms:+923001234567?body=Assalam%20o%20Alaikum...", or null if the
  /// number is not valid. The message is made link-safe by hand, because
  /// some phones show a "+" instead of a space otherwise.
  static Uri? smsLink(String phone, String message) {
    final String? number = PakistaniPhone.normalize(phone);
    if (number == null) return null;
    return Uri.parse('sms:$number?body=${Uri.encodeComponent(message)}');
  }

  /// Opens the dialer. False if it could not be opened.
  static Future<bool> call(String phone) => _open(callLink(phone));

  /// Opens the messaging app with the message ready. False on failure.
  static Future<bool> sms(String phone, String message) =>
      _open(smsLink(phone, message));

  static Future<bool> _open(Uri? link) async {
    if (link == null) return false;
    try {
      return await launchUrl(link, mode: LaunchMode.externalApplication);
    } catch (error, stack) {
      logError('Open a call or SMS', error, stack);
      return false;
    }
  }
}
