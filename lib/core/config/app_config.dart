/// Switches that are chosen when the app is BUILT (never secrets).
class AppConfig {
  AppConfig._();

  /// Sign in with a phone number (SMS code). OFF, because every SMS costs
  /// money and needs the paid Firebase plan. To turn it on, build with
  /// `--dart-define=PHONE_LOGIN=true` (after enabling Phone sign-in in
  /// the Firebase console).
  static const bool phoneLogin = bool.fromEnvironment('PHONE_LOGIN');

  /// The web pages Google Play asks for (they are in the web/ folder and
  /// go online with `firebase deploy --only hosting`).
  static const String privacyPolicyUrl =
      'https://udhaar-khata-22658.web.app/privacy-policy.html';
  static const String deleteAccountUrl =
      'https://udhaar-khata-22658.web.app/delete-account.html';

  /// Tests only: the computer running the local Firebase emulators, e.g.
  /// `--dart-define=FIREBASE_EMULATOR=127.0.0.1`. Ignored in release
  /// builds. Empty = the real Firebase project.
  static const String firebaseEmulator = String.fromEnvironment(
    'FIREBASE_EMULATOR',
  );
}
