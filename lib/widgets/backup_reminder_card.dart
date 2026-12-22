import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';

/// A gentle note on Home when the last backup is old (or never made):
/// "Back up your khata · Last backup: 9 days ago" with Back up / Later.
class BackupReminderCard extends StatelessWidget {
  final DateTime? lastBackupAt;
  final VoidCallback onBackUp;
  final VoidCallback onLater;

  const BackupReminderCard({
    super.key,
    required this.lastBackupAt,
    required this.onBackUp,
    required this.onLater,
  });

  @override
  Widget build(BuildContext context) {
    final DateTime? last = lastBackupAt;
    return Card(
      color: AppColors.dueSoon.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        // The words get the full width; the buttons sit on their own
        // line underneath, so nothing is squeezed on a small phone.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.cloud_upload_outlined,
                  color: AppColors.dueSoon,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Back up your khata', style: AppTextStyles.bodyBold),
                      Text(
                        last == null
                            ? 'Last backup: never'
                            : 'Last backup: ${formatRelativeDay(last, DateTime.now())}',
                        style: AppTextStyles.small,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // OverflowBar puts the buttons side by side, or one under
            // the other if even that doesn't fit.
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: AppSpacing.sm,
              children: [
                TextButton(onPressed: onLater, child: const Text('Later')),
                FilledButton(onPressed: onBackUp, child: const Text('Back up')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
