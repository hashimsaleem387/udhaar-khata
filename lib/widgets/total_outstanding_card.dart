import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../services/privacy_controller.dart';
import 'masked_amount.dart';

/// The top card on the home screen: "Total Udhaar Outstanding", hidden
/// behind the eye, with the overdue part under it (hidden too).
class TotalOutstandingCard extends StatelessWidget {
  /// Everything customers owe, in paisa.
  final int totalPaisa;

  /// The overdue part, in paisa.
  final int overduePaisa;

  const TotalOutstandingCard({
    super.key,
    required this.totalPaisa,
    required this.overduePaisa,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total Udhaar Outstanding', style: AppTextStyles.label),
            MaskedAmount(
              amountPaisa: totalPaisa,
              id: PrivacyController.totalId,
              style: AppTextStyles.amountLarge.copyWith(color: AppColors.gave),
              eyeSize: 24,
            ),
            // Same id: it shows and hides together with the total.
            MaskedAmount(
              amountPaisa: overduePaisa,
              id: PrivacyController.totalId,
              prefix: 'Overdue: ',
              showEye: false,
              style: AppTextStyles.small,
            ),
          ],
        ),
      ),
    );
  }
}
