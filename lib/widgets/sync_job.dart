import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import '../data/khata_merge.dart';
import '../services/backup_format.dart';
import '../services/sync/shop_sync.dart';

/// A problem with signing in, shops or sync, in plain words.
String friendlySyncError(Object error) {
  if (error is ShopSyncException ||
      error is BackupException ||
      error is KhataMismatchException) {
    return '$error';
  }
  final String text = '$error';
  if (text.contains('TimeoutException') ||
      text.contains('unavailable') ||
      text.contains('network')) {
    return 'No internet. Connect and try again.';
  }
  if (text.contains('popup-blocked')) {
    return 'The browser blocked Google\'s window. Allow pop-ups for this '
        'page and try again.';
  }
  if (text.contains('unauthorized-domain') ||
      text.contains('operation-not-allowed') ||
      text.contains('clientConfigurationError')) {
    return 'Google sign-in is not set up for this version of the app yet.';
  }
  if (text.contains('permission-denied')) {
    return 'Not allowed. Check the code, or ask the shop owner.';
  }
  if (text.contains('invalid-verification-code')) {
    return 'That code is not right. Check the SMS and try again.';
  }
  if (text.contains('too-many-requests')) {
    return 'Too many tries. Please wait a while.';
  }
  return 'Something went wrong. Please try again.';
}

/// For screens that start a slow job (sign in, create shop...): shows a
/// spinner while it runs, and any problem in plain words.
mixin SyncJob<T extends StatefulWidget> on State<T> {
  bool busy = false;

  /// True if the job finished without a problem.
  Future<bool> run(Future<void> Function() job) async {
    if (busy) return false;
    setState(() => busy = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await job();
      return true;
    } catch (error, stack) {
      logError('Shop job failed', error, stack);
      messenger.showSnackBar(SnackBar(content: Text(friendlySyncError(error))));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// [child] with a spinner on top while [busy].
  Widget withSpinner(Widget child) => Stack(
    children: [
      child,
      if (busy)
        const Positioned.fill(
          child: ColoredBox(
            color: Color(0x66000000),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
    ],
  );
}
