import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../services/action_lists.dart';
import '../../services/privacy_controller.dart';
import '../masked_amount.dart';

/// "What to do today" (D2): one row per list with how many customers
/// and how much money. Tap a row to see the people and remind them all.
class ActionListsCard extends StatelessWidget {
  final List<ActionList> lists;
  final void Function(ActionList list) onOpen;

  const ActionListsCard({super.key, required this.lists, required this.onOpen});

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
              child: Text('What to do today', style: AppTextStyles.bodyBold),
            ),
            for (final ActionList list in lists) _row(list),
          ],
        ),
      ),
    );
  }

  Widget _row(ActionList list) {
    final int count = list.items.length;
    return ListTile(
      dense: true,
      leading: Icon(
        _iconOf(list.kind),
        color: count == 0 ? AppColors.onTrack : AppColors.primary,
      ),
      title: Text(list.kind.title, style: AppTextStyles.body),
      subtitle: count == 0
          ? Text('Nobody', style: AppTextStyles.small)
          : Row(
              children: [
                Text(
                  '$count ${count == 1 ? 'customer' : 'customers'} · ',
                  style: AppTextStyles.small,
                ),
                MaskedAmount(
                  amountPaisa: list.totalPaisa,
                  id: PrivacyController.analyticsId,
                  showEye: false,
                  style: AppTextStyles.small,
                ),
              ],
            ),
      trailing: count == 0 ? null : const Icon(Icons.chevron_right),
      onTap: count == 0 ? null : () => onOpen(list),
    );
  }

  static IconData _iconOf(ActionListKind kind) {
    switch (kind) {
      case ActionListKind.promisesDue:
        return Icons.handshake_outlined;
      case ActionListKind.pastDue:
        return Icons.event_busy_outlined;
      case ActionListKind.brokenPromises:
        return Icons.heart_broken_outlined;
      case ActionListKind.paidNothing:
        return Icons.money_off_outlined;
      case ActionListKind.oldDues:
        return Icons.history;
      case ActionListKind.disappearing:
        return Icons.person_off_outlined;
      case ActionListKind.overLimit:
        return Icons.warning_amber;
    }
  }
}
