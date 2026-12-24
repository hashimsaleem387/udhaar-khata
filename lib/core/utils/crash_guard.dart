import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/sync/cloud_problem.dart';
import 'safe_log.dart';
import 'save_problem.dart';

/// The last safety net, for errors nobody expected. The real error goes
/// in the log, the app keeps running, and the person sees a calm
/// message instead of a red or grey screen.
void installCrashGuard(GlobalKey<NavigatorState> navigatorKey) {
  // Errors while drawing a screen or handling a tap.
  final FlutterExceptionHandler? before = FlutterError.onError;
  FlutterError.onError = (details) {
    logError(
      'the app (${details.library ?? 'Flutter'})',
      details.exception,
      details.stack,
    );
    before?.call(details);
  };
  // Errors in work nobody waited for.
  PlatformDispatcher.instance.onError = (error, stack) {
    logError('background work', error, stack);
    _tell(navigatorKey, error);
    return true; // handled: don't close the app
  };
  // A part of a screen that can't be drawn.
  ErrorWidget.builder = (details) => const BrokenPart();
}

DateTime? _toldAt;

/// One message at a time, at most every 10 seconds. A bad connection is
/// already shown by the cloud icon, so it gets no extra message.
void _tell(GlobalKey<NavigatorState> navigatorKey, Object error) {
  final BuildContext? context = navigatorKey.currentContext;
  if (context == null || mayBeNetwork(error)) return;
  final DateTime now = DateTime.now();
  final DateTime? last = _toldAt;
  if (last != null && now.difference(last) < const Duration(seconds: 10)) {
    return;
  }
  _toldAt = now;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        saveProblem(
          error,
          'Something went wrong. Check your last change, and try again.',
        ),
      ),
    ),
  );
}

/// Shown in place of a part that can't be drawn. It needs nothing from
/// the rest of the app, because that may be what is broken.
class BrokenPart extends StatelessWidget {
  const BrokenPart({super.key});

  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: Color(0xFFF1F5F4),
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'This part could not be shown. Your khata is safe. Go back and '
            'open it again.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF334155),
              fontSize: 14,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    ),
  );
}
