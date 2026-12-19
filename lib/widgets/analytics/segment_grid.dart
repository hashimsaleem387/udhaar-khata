import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../models/scores.dart';

/// Loyalty × trust as a 2×2 grid with the number of customers in each
/// group, plus the "New" count. Tap a group to see who is in it.
///
///                 low trust        high trust
///   high loyalty  Watch closely    Champions
///   low loyalty   Problem          Occasional good
class SegmentGrid extends StatelessWidget {
  final Map<CustomerSegment, List<int>> segments;
  final void Function(CustomerSegment segment) onOpen;

  const SegmentGrid({super.key, required this.segments, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Customer groups', style: AppTextStyles.bodyBold),
            Text(
              'Loyalty (how often they come) × trust (how well they pay)',
              style: AppTextStyles.small,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                const SizedBox(width: 20),
                Expanded(child: _axis('Low trust')),
                Expanded(child: _axis('High trust')),
              ],
            ),
            Row(
              children: [
                _sideAxis('Loyal'),
                _cell(CustomerSegment.watchClosely, AppColors.dueSoon),
                _cell(CustomerSegment.champions, AppColors.got),
              ],
            ),
            Row(
              children: [
                _sideAxis('Rare'),
                _cell(CustomerSegment.problem, AppColors.gave),
                _cell(CustomerSegment.occasionalGood, AppColors.primary),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            _newRow(),
          ],
        ),
      ),
    );
  }

  Widget _axis(String text) =>
      Text(text, textAlign: TextAlign.center, style: AppTextStyles.small);

  Widget _sideAxis(String text) => SizedBox(
    width: 20,
    child: RotatedBox(
      quarterTurns: 3,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppTextStyles.small,
      ),
    ),
  );

  Widget _cell(CustomerSegment segment, Color color) {
    final int count = segments[segment]?.length ?? 0;
    return Expanded(
      child: Padding(
        // 2px each side = the gap between cells.
        padding: const EdgeInsets.all(2),
        child: Material(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            onTap: count == 0 ? null : () => onOpen(segment),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$count', style: AppTextStyles.title),
                  Text(segment.label, style: AppTextStyles.bodyBold),
                  Text(
                    segment.advice,
                    style: AppTextStyles.small.copyWith(fontSize: 11),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _newRow() {
    final int count = segments[CustomerSegment.newCustomer]?.length ?? 0;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.fiber_new_outlined),
      title: Text('$count new (not enough history yet)'),
      trailing: count == 0 ? null : const Icon(Icons.chevron_right),
      onTap: count == 0 ? null : () => onOpen(CustomerSegment.newCustomer),
    );
  }
}
