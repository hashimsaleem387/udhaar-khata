import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import '../services/sync/cloud_problem.dart';

/// For screens that start a slow job (sign in, create shop...): shows a
/// spinner while it runs, and any problem in plain words with "Retry".
/// Nothing typed on the screen is lost.
mixin SyncJob<T extends StatefulWidget> on State<T> {
  bool busy = false;

  /// True if the job finished without a problem.
  Future<bool> run(Future<void> Function() job) async {
    if (busy) return false;
    setState(() => busy = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    try {
      await job();
      return true;
    } catch (error, stack) {
      logError('Shop job (${cloudErrorCode(error)})', error, stack);
      final String problem = await explainCloudError(error);
      messenger.showSnackBar(
        SnackBar(
          content: Text(problem),
          duration: const Duration(seconds: 12),
          persist: false,
          action: mounted
              ? SnackBarAction(
                  label: 'Retry',
                  onPressed: () {
                    if (mounted) run(job);
                  },
                )
              : null,
        ),
      );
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
