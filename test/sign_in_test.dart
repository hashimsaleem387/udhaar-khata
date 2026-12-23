import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/core/config/app_config.dart';
import 'package:udhaar_khata/firebase_options.dart';
import 'package:udhaar_khata/services/sync/sign_in_service.dart';
import 'package:udhaar_khata/widgets/sync_job.dart';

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
      friendlySyncError('[firebase_auth/popup-blocked] x'),
      contains('Allow pop-ups'),
    );
    expect(
      friendlySyncError('[firebase_auth/unauthorized-domain] x'),
      contains('not set up'),
    );
    expect(
      friendlySyncError('[firebase_auth/network-request-failed] x'),
      contains('No internet'),
    );
  });
}
