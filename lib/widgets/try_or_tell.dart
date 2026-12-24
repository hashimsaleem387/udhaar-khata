import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import '../core/utils/save_problem.dart';

/// For small jobs without a form (delete, undo, archive, a switch): if
/// [job] fails, the real error goes in the log and the person sees
/// [problem] with "Retry". Never fails silently.
///
/// [job] may run again, so put everything that belongs to it inside.
/// Get the [messenger] before any `await`. True if it worked.
Future<bool> tryOrTell(
  ScaffoldMessengerState messenger,
  Future<void> Function() job, {
  required String problem,
}) async {
  try {
    await job();
    return true;
  } catch (error, stack) {
    logError(problem, error, stack);
    // The whole app may be closing.
    if (!messenger.mounted) return false;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(saveProblem(error, problem)),
          duration: const Duration(seconds: 10),
          persist: false,
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () => tryOrTell(messenger, job, problem: problem),
          ),
        ),
      );
    return false;
  }
}
