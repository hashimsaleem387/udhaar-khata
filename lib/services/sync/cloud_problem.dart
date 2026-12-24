import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

import '../../core/net/internet_check.dart';
import '../../data/khata_merge.dart';
import '../backup_format.dart';
import 'shop_sync.dart';

/// The error's own code for the log and support, e.g. "permission-denied".
String cloudErrorCode(Object error) => switch (error) {
  FirebaseException(:final code) => code,
  TimeoutException() => 'timeout',
  _ => '${error.runtimeType}',
};

/// Errors that CAN mean "no internet", but just as well "slow server".
/// Only [hasInternet] can tell which.
bool mayBeNetwork(Object error) {
  final String code = cloudErrorCode(error);
  return const {
        'timeout',
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
      }.contains(code) ||
      '$error'.contains('SocketException') ||
      '$error'.contains('NETWORK_ERROR');
}

/// Works out what really went wrong and says it in plain words. "No
/// internet" is only ever said after checking that there is none.
Future<String> explainCloudError(
  Object error, {
  Future<bool> Function() online = hasInternet,
}) async =>
    cloudErrorText(error, online: mayBeNetwork(error) ? await online() : true);

/// A problem with signing in, shops or sync, in plain words.
String cloudErrorText(Object error, {required bool online}) {
  if (error is ShopSyncException ||
      error is BackupException ||
      error is KhataMismatchException) {
    return '$error';
  }
  final String code = cloudErrorCode(error);
  if (mayBeNetwork(error)) {
    return online
        ? 'The server is slow to answer. Nothing is lost, please try again. '
              '($code)'
        : 'No internet. Connect and try again.';
  }
  final String text = '$error';
  if (text.contains('popup-blocked')) {
    return 'The browser blocked Google\'s window. Allow pop-ups for this '
        'page and try again.';
  }
  if (text.contains('unauthorized-domain') ||
      text.contains('operation-not-allowed') ||
      text.contains('reauth') ||
      text.contains('clientConfigurationError') ||
      text.contains('providerConfigurationError')) {
    return 'Google sign-in is not set up for this version of the app yet.';
  }
  if (text.contains('invalid-verification-code')) {
    return 'That code is not right. Check the SMS and try again.';
  }
  if (text.contains('too-many-requests')) {
    return 'Too many tries. Please wait a while.';
  }
  return switch (code) {
    'permission-denied' =>
      'The server did not allow this. Update the app and try again. ($code)',
    'unauthenticated' ||
    'user-token-expired' ||
    'user-disabled' => 'Please sign out and sign in again. ($code)',
    'resource-exhausted' =>
      'The server is full for today. Please try again tomorrow. ($code)',
    'not-found' || 'failed-precondition' =>
      'The server is not ready yet. Please try again later. ($code)',
    _ => 'Something went wrong. Please try again. ($code)',
  };
}
