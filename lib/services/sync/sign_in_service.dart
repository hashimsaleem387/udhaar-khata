import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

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
    final GoogleSignInAccount account;
    try {
      account = await (await _google()).authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
    await FirebaseAuth.instance.signInWithCredential(
      GoogleAuthProvider.credential(idToken: account.authentication.idToken),
    );
    return true;
  }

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

  Future<void> signOut() async {
    try {
      await (await _google()).signOut();
    } catch (_) {
      // Not signed in with Google, or no Google on this phone.
    }
    await FirebaseAuth.instance.signOut();
  }
}
