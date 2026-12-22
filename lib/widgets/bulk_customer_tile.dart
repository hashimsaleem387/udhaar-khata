import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../models/customer.dart';
import '../services/privacy_controller.dart';
import 'masked_amount.dart';

/// One customer in the bulk reminder list: a tick box, what they owe,
/// when they were last reminded, and (optionally) their message.
/// Customers without a phone can't be ticked.
class BulkCustomerTile extends StatelessWidget {
  final Customer customer;
  final bool selected;
  final ValueChanged<bool> onChanged;

  /// When they were last sent a reminder, or null.
  final DateTime? lastReminded;

  /// Their personalized message, shown when previews are on.
  final String? preview;

  const BulkCustomerTile({
    super.key,
    required this.customer,
    required this.selected,
    required this.onChanged,
    this.lastReminded,
    this.preview,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasPhone = customer.phone != null;
    final DateTime? last = lastReminded;
    final String? preview = this.preview;
    final String note = !hasPhone
        ? 'No phone number'
        : last == null
        ? 'Never reminded'
        : 'Reminded ${formatRelativeDay(last, DateTime.now())}';

    return CheckboxListTile(
      value: hasPhone && selected,
      onChanged: hasPhone ? (on) => onChanged(on ?? false) : null,
      controlAffinity: ListTileControlAffinity.leading,
      title: Row(
        children: [
          Expanded(
            child: Text(
              customer.name,
              style: AppTextStyles.bodyBold,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          // Flexible: on a narrow phone a big amount shrinks to fit.
          Flexible(
            child: MaskedAmount(
              amountPaisa: customer.balancePaisa,
              id: PrivacyController.remindersId,
              style: AppTextStyles.amount.copyWith(color: AppColors.gave),
            ),
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(note, style: AppTextStyles.small),
          if (preview != null && hasPhone)
            Container(
              margin: const EdgeInsets.only(top: AppSpacing.xs),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
              child: Text(preview, style: AppTextStyles.small),
            ),
        ],
      ),
    );
  }
}
