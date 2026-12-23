import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/config/app_config.dart';
import 'package:udhaar_khata/firebase_options.dart';
import 'package:udhaar_khata/services/sync/sign_in_service.dart';
import 'package:udhaar_khata/services/sync/cloud_problem.dart';

void main() {
  test('uses Udhaar Khata\'s own Firebase project, on the phone and web', () {
    expect(DefaultFirebaseOptions.android.projectId, 'udhaar-khata-22658');
    expect(DefaultFirebaseOptions.web.projectId, 'udhaar-khata-22658');
  });

  test('phone number sign-in (paid SMS) is off', () {
    expect(AppConfig.phoneLogin, isFalse);
  });

  test('closing Google\'s window is not an error', () {
    expect(SignInService.isPopupCancelled('popup-closed-by-user'), isTrue);
    expect(SignInService.isPopupCancelled('popup-blocked'), isFalse);
    expect(SignInService.isPopupCancelled('network-request-failed'), isFalse);
  });

  test('sign-in problems are shown in plain words', () {
    expect(
      cloudErrorText('[firebase_auth/popup-blocked] x', online: true),
      contains('Allow pop-ups'),
    );
    expect(
      cloudErrorText('[firebase_auth/unauthorized-domain] x', online: true),
      contains('not set up'),
    );
  });

  FirebaseException firestore(String code) =>
      FirebaseException(plugin: 'cloud_firestore', code: code);

  test('"No internet" is only said when there really is none', () async {
    final List<Object> networkLike = [
      firestore('unavailable'),
      FirebaseException(plugin: 'auth', code: 'network-request-failed'),
      TimeoutException('x', const Duration(seconds: 15)),
    ];
    for (final Object error in networkLike) {
      expect(
        await explainCloudError(error, online: () async => false),
        contains('No internet'),
      );
      // The internet works: the server was slow, so don't blame the internet.
      final String text = await explainCloudError(
        error,
        online: () async => true,
      );
      expect(text, isNot(contains('nternet')));
      expect(text, contains(cloudErrorCode(error)));
    }
  });

  test('a refusal by the server is never called an internet problem', () async {
    for (final String code in [
      'permission-denied',
      'unauthenticated',
      'not-found',
      'resource-exhausted',
      'internal',
    ]) {
      final String text = await explainCloudError(
        firestore(code),
        online: () async => fail('must not even ask'),
      );
      expect(text, isNot(contains('nternet')));
      expect(text, contains(code), reason: 'the real code helps support');
    }
  });
}
