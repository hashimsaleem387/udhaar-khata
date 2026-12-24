import 'package:flutter/material.dart';

import 'empty_state.dart';

/// Shown when a list could not be READ. Never show the "nothing here
/// yet" page then: it would look as if the khata was gone.
class LoadFailed extends StatelessWidget {
  /// "Could not load customers".
  final String title;
  final VoidCallback onRetry;

  const LoadFailed({super.key, required this.title, required this.onRetry});

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.error_outline,
    title: title,
    message: 'Your saved khata is not changed.',
    actionLabel: 'Retry',
    actionIcon: Icons.refresh,
    onAction: onRetry,
  );
}
