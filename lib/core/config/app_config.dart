/// Switches that are chosen when the app is BUILT (never secrets).
class AppConfig {
  AppConfig._();

  /// Sign in with a phone number (SMS code). OFF, because every SMS costs
  /// money and needs the paid Firebase plan. To turn it on, build with
  /// `--dart-define=PHONE_LOGIN=true` (after enabling Phone sign-in in
  /// the Firebase console).
  static const bool phoneLogin = bool.fromEnvironment('PHONE_LOGIN');

  /// Tests only: the computer running the local Firebase emulators, e.g.
  /// `--dart-define=FIREBASE_EMULATOR=127.0.0.1`. Ignored in release
  /// builds. Empty = the real Firebase project.
  static const String firebaseEmulator = String.fromEnvironment(
    'FIREBASE_EMULATOR',
  );
}
