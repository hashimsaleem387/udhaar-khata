import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/utils/safe_log.dart';

/// Blocks screenshots and screen recording, and hides the app's preview in
/// the recent-apps screen (Android's FLAG_SECURE).
///
/// The real work is done by a few lines of Android code in MainActivity.kt;
/// this class "phones" it through a MethodChannel. It does nothing on the
/// web or other platforms.
class ScreenSecurity {
  ScreenSecurity._();

  static const MethodChannel _channel = MethodChannel(
    'udhaar_khata/screen_security',
  );

  /// True only on Android.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Turns the screenshot block on or off.
  static Future<void> setEnabled(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setSecure', {'enabled': enabled});
    } catch (error, stack) {
      // E.g. in tests, where there is no Android side.
      logError('Could not change the screenshot block', error, stack);
    }
  }
}
