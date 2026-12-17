import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';

/// The card at the top of the home screen: "You will get Rs X".
class SummaryCard extends StatelessWidget {
  /// Total udhaar of all customers, in rupees.
  final int total;

  const SummaryCard({super.key, required this.total});

  @override
  Widget build(BuildContext context) {
    // Card colour and rounded corners come from AppTheme automatically.
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          // Text on the left, amount on the right.
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('You will get', style: AppTextStyles.body),
            Text(
              'Rs $total',
              style: AppTextStyles.amountLarge.copyWith(color: AppColors.gave),
            ),
          ],
        ),
      ),
    );
  }
}
