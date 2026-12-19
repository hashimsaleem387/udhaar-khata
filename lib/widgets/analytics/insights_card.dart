import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../services/insights_service.dart';
import '../../services/privacy_controller.dart';
import '../masked_text.dart';

/// "Insights" (D5): up to 5 short sentences, the most money first.
/// An insight about certain customers can be tapped to see them.
class InsightsCard extends StatelessWidget {
  final List<Insight> insights;
  final void Function(Insight insight) onOpen;

  const InsightsCard({super.key, required this.insights, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Text('Insights', style: AppTextStyles.bodyBold),
            ),
            if (insights.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'Nothing worrying right now.',
                  style: AppTextStyles.small,
                ),
              ),
            for (final Insight i in insights)
              ListTile(
                dense: true,
                leading: _icon(i.level),
                title: MaskedText(
                  i.text,
                  id: PrivacyController.analyticsId,
                  style: AppTextStyles.body,
                ),
                trailing: i.customerIds.isEmpty
                    ? null
                    : const Icon(Icons.chevron_right),
                onTap: i.customerIds.isEmpty ? null : () => onOpen(i),
              ),
          ],
        ),
      ),
    );
  }

  /// Status icons always come with words, never colour alone.
  Widget _icon(InsightLevel level) {
    switch (level) {
      case InsightLevel.good:
        return const Icon(Icons.trending_up, color: AppColors.got);
      case InsightLevel.info:
        return const Icon(Icons.info_outline, color: AppColors.primary);
      case InsightLevel.warning:
        return const Icon(Icons.warning_amber, color: AppColors.dueSoon);
    }
  }
}
