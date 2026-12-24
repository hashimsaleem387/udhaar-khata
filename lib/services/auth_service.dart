import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import '../core/utils/safe_log.dart';

/// Asks for the phone's own fingerprint, face, PIN or pattern.
///
/// We never see or store the PIN: the phone checks it and only tells us
/// "yes" or "no". On the web there is no such check, so everything here
/// answers "yes" there and the privacy features just don't lock.
class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  final LocalAuthentication _auth = LocalAuthentication();

  /// True while the fingerprint/PIN screen is open. That screen briefly
  /// sends our app to the background, which must NOT hide amounts or
  /// lock the app again.
  bool get isAuthenticating => _isAuthenticating;
  bool _isAuthenticating = false;

  /// True on phones (Android/iOS), where local_auth works.
  bool get isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// True if the phone has a screen lock (PIN, pattern, fingerprint...)
  /// that we can ask for.
  Future<bool> canAuthenticate() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (error, stack) {
      logError('Could not check the screen lock', error, stack);
      return false;
    }
  }

  /// Shows the fingerprint/PIN screen. True if the person passed.
  ///
  /// If the phone has no screen lock at all, this answers true: locking
  /// you out of your own khata would be worse than not locking.
  Future<bool> authenticate(String reason) async {
    if (!await canAuthenticate()) return true;
    _isAuthenticating = true;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // false = the phone's PIN/pattern also works, not only fingerprint.
        biometricOnly: false,
      );
    } on LocalAuthException catch (error) {
      // Cancelled, too many tries, etc.
      debugPrint('Authentication not passed: ${error.code}');
      return false;
    } catch (error, stack) {
      logError('Authentication error', error, stack);
      return false;
    } finally {
      _isAuthenticating = false;
    }
  }
}
