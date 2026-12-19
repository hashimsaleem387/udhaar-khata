import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/theme/chart_colors.dart';
import '../../services/analytics_service.dart';
import '../../services/privacy_controller.dart';
import '../masked_amount.dart';

/// How old the unpaid udhaar is: one bar split by age (lighter = newer,
/// darker = older), then one row per age group with amount and number of
/// customers. Tap a row to see those customers.
class AgingCard extends StatelessWidget {
  final List<AgingTotal> aging;
  final void Function(AgingTotal bucket) onOpen;

  const AgingCard({super.key, required this.aging, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final int total = aging.fold(0, (sum, a) => sum + a.amountPaisa);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('How old is the udhaar?', style: AppTextStyles.bodyBold),
            Text(
              'Oldest udhaar is paid first (FIFO)',
              style: AppTextStyles.small,
            ),
            const SizedBox(height: AppSpacing.md),
            if (total > 0) _bar(total) else _emptyBar(),
            const SizedBox(height: AppSpacing.sm),
            for (int i = 0; i < aging.length; i++) _row(aging[i], i),
          ],
        ),
      ),
    );
  }

  /// The split bar. Each part has its own block with a 2px gap, so the
  /// parts stay apart without borders. Proportions don't show amounts.
  Widget _bar(int total) {
    final List<Widget> parts = [];
    for (int i = 0; i < aging.length; i++) {
      final int amount = aging[i].amountPaisa;
      if (amount == 0) continue;
      if (parts.isNotEmpty) parts.add(const SizedBox(width: 2));
      parts.add(
        Expanded(
          // At least 1 so a tiny amount is still visible.
          flex: (amount * 1000 ~/ total).clamp(1, 1000),
          child: Container(
            height: 20,
            decoration: BoxDecoration(
              color: ChartColors.aging[i],
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      );
    }
    return Row(children: parts);
  }

  Widget _emptyBar() => Container(
    height: 20,
    decoration: BoxDecoration(
      color: AppColors.segmentBg,
      borderRadius: BorderRadius.circular(4),
    ),
    alignment: Alignment.center,
    child: Text('Nothing unpaid', style: AppTextStyles.small),
  );

  Widget _row(AgingTotal a, int index) {
    final int count = a.customerIds.length;
    return InkWell(
      onTap: count == 0 ? null : () => onOpen(a),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            // The colour key, next to the words (never colour alone).
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: ChartColors.aging[index],
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(a.bucket.label, style: AppTextStyles.body)),
            Text(
              '$count ${count == 1 ? 'customer' : 'customers'}  ',
              style: AppTextStyles.small,
            ),
            MaskedAmount(
              amountPaisa: a.amountPaisa,
              id: PrivacyController.analyticsId,
              showEye: false,
              style: AppTextStyles.bodyBold,
            ),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: count == 0 ? Colors.transparent : AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
