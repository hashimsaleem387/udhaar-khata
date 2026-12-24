import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../core/utils/safe_log.dart';

/// The ways to sign in: Google, and an SMS code (only used when
/// `AppConfig.phoneLogin` is on).
class SignInService {
  SignInService._();

  static final SignInService instance = SignInService._();

  bool _googleReady = false;

  Future<GoogleSignIn> _google() async {
    final GoogleSignIn google = GoogleSignIn.instance;
    if (!_googleReady) {
      await google.initialize();
      _googleReady = true;
    }
    return google;
  }

  /// Opens the Google account picker. Returns false if cancelled.
  Future<bool> google() async {
    if (kIsWeb) return _googleInBrowser();
    final GoogleSignInAccount account;
    try {
      account = await (await _google()).authenticate();
    } on GoogleSignInException catch (error) {
      if (isGoogleCancelled(error)) return false;
      rethrow;
    }
    await FirebaseAuth.instance
        .signInWithCredential(
          GoogleAuthProvider.credential(
            idToken: account.authentication.idToken,
          ),
        )
        .timeout(const Duration(seconds: 25));
    return true;
  }

  /// On the web Firebase opens Google's own sign-in window.
  Future<bool> _googleInBrowser() async {
    try {
      await FirebaseAuth.instance.signInWithPopup(
        GoogleAuthProvider()
          // Always ask which account: a shop computer is often shared.
          ..setCustomParameters({'prompt': 'select_account'}),
      );
      return true;
    } on FirebaseAuthException catch (error) {
      if (isPopupCancelled(error.code)) return false;
      rethrow;
    }
  }

  /// The person closed Google's window (or opened it twice): not an error.
  @visibleForTesting
  static bool isPopupCancelled(String code) => const {
    'popup-closed-by-user',
    'cancelled-popup-request',
    'user-cancelled',
  }.contains(code);

  /// Did the person close Google's window? Google also says "canceled"
  /// when it refuses the app itself ("[16] Account reauth failed": the
  /// app's signing key is not registered). That must be shown, or the
  /// button would seem to do nothing.
  @visibleForTesting
  static bool isGoogleCancelled(GoogleSignInException error) =>
      error.code == GoogleSignInExceptionCode.canceled &&
      !(error.description ?? '').toLowerCase().contains('reauth');

  /// Sends an SMS code to a number like "+923001234567". Returns the id
  /// needed by [confirmCode], or null if the phone read the SMS by itself
  /// and is already signed in.
  Future<String?> sendCode(String phone) {
    final Completer<String?> done = Completer();
    unawaited(
      FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (credential) async {
          try {
            await FirebaseAuth.instance.signInWithCredential(credential);
            if (!done.isCompleted) done.complete(null);
          } catch (error, stack) {
            if (!done.isCompleted) done.completeError(error, stack);
          }
        },
        verificationFailed: (error) {
          if (!done.isCompleted) done.completeError(error);
        },
        codeSent: (id, _) {
          if (!done.isCompleted) done.complete(id);
        },
        codeAutoRetrievalTimeout: (_) {},
      ),
    );
    return done.future;
  }

  Future<void> confirmCode(String verificationId, String code) async {
    await FirebaseAuth.instance.signInWithCredential(
      PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: code,
      ),
    );
  }

  /// Asks who it is once more, before deleting the account (Firebase
  /// wants a fresh sign-in for that). False if cancelled.
  Future<bool> confirmIdentity() async {
    final User user = FirebaseAuth.instance.currentUser!;
    if (kIsWeb) {
      try {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
        return true;
      } on FirebaseAuthException catch (error) {
        if (isPopupCancelled(error.code)) return false;
        rethrow;
      }
    }
    final GoogleSignInAccount account;
    try {
      account = await (await _google()).authenticate();
    } on GoogleSignInException catch (error) {
      if (isGoogleCancelled(error)) return false;
      rethrow;
    }
    await user
        .reauthenticateWithCredential(
          GoogleAuthProvider.credential(
            idToken: account.authentication.idToken,
          ),
        )
        .timeout(const Duration(seconds: 25));
    return true;
  }

  Future<void> signOut() async {
    try {
      if (!kIsWeb) await (await _google()).signOut();
    } catch (error, stack) {
      // Not signed in with Google, or no Google on this phone.
      logError('Google sign-out', error, stack);
    }
    await FirebaseAuth.instance.signOut();
  }
}
