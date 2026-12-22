import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';

/// What a screen shows when there is nothing in a list yet:
///
///        ( icon )        <- in a soft teal circle
///     No customers yet
///   Tap below to add one
///   [ + Add customer ]   <- optional button
///
/// Used for "No customers yet", "No entries yet", no search results
/// and loading errors, so they all look the same.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;

  /// Optional extra line under the title, e.g. what to tap next.
  final String? message;

  /// Optional button, e.g. "Add customer". Both must be given.
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final String? message = this.message;
    final String? actionLabel = this.actionLabel;
    final VoidCallback? onAction = this.onAction;

    return Center(
      // Scrollable, so it never overflows on a small phone or when the
      // keyboard is open.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Fades and grows in gently instead of popping up.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.85, end: 1),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 44, color: AppColors.primary),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: AppTextStyles.bodyBold,
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                message,
                style: AppTextStyles.small,
                textAlign: TextAlign.center,
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton.tonalIcon(
                onPressed: onAction,
                icon: Icon(actionIcon ?? Icons.add),
                label: Text(actionLabel, textAlign: TextAlign.center),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
