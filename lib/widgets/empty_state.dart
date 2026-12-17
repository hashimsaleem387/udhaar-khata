import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';

/// What a screen shows when there is nothing in a list yet:
/// a big grey icon, a short title and a hint about what to do next.
///
/// Used for "No customers yet", "No entries yet", no search results
/// and loading errors, so they all look the same.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;

  /// Optional extra line under the title, e.g. what to tap next.
  final String? message;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    final String? message = this.message;

    return Center(
      // Scrollable, so it never overflows on a small phone or when the
      // keyboard is open.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: AppColors.border),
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
          ],
        ),
      ),
    );
  }
}
