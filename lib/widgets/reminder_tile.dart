import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../models/reminder.dart';
import '../models/reminder_item.dart';
import 'customer_avatar.dart';

/// One reminder in a list: who, when, how (WhatsApp/SMS), its status,
/// and the first lines of the message.
class ReminderTile extends StatelessWidget {
  final ReminderItem item;

  /// Show the customer's name (off on one customer's own history).
  final bool showCustomer;

  /// Buttons at the end, e.g. Send and Skip.
  final Widget? trailing;

  final VoidCallback? onTap;

  const ReminderTile({
    super.key,
    required this.item,
    this.showCustomer = true,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Reminder r = item.reminder;
    final DateTime when = r.sentAt ?? r.scheduledAt;
    final String info = [
      r.kind.label,
      r.channel.label,
      formatDateTime(when),
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      leading: showCustomer ? CustomerAvatar(customer: item.customer) : null,
      title: Row(
        children: [
          Expanded(
            child: Text(
              showCustomer ? item.customer.name : info,
              style: AppTextStyles.bodyBold,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          // Shrinks a little with very big text instead of overflowing.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _StatusChip(status: r.status),
            ),
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showCustomer) Text(info, style: AppTextStyles.small),
          const SizedBox(height: AppSpacing.xs),
          Text(
            r.renderedMessage,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.small.copyWith(color: AppColors.textPrimary),
          ),
        ],
      ),
      trailing: trailing,
      isThreeLine: true,
    );
  }
}

/// A small coloured label: Sent (green), To send (amber), Failed (red)...
class _StatusChip extends StatelessWidget {
  final ReminderStatus status;

  const _StatusChip({required this.status});

  Color get _color {
    switch (status) {
      case ReminderStatus.sent:
        return AppColors.got;
      case ReminderStatus.due:
        return AppColors.dueSoon;
      case ReminderStatus.failed:
        return AppColors.gave;
      case ReminderStatus.scheduled:
        return AppColors.primary;
      case ReminderStatus.skipped:
      case ReminderStatus.cancelled:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Text(
        status.label,
        style: AppTextStyles.small.copyWith(
          color: _color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
