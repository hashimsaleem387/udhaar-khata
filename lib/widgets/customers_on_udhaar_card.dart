import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';

/// The second card on the home screen: how many customers owe money.
/// A count is not secret, so it is always visible (no eye).
///
/// "7 customers · 2 overdue · 1 promise due today"
class CustomersOnUdhaarCard extends StatelessWidget {
  final int customersOwing;
  final int overdueCustomers;
  final int promisesDueToday;

  /// What tapping the card does. Null = not tappable.
  final VoidCallback? onTap;

  const CustomersOnUdhaarCard({
    super.key,
    required this.customersOwing,
    required this.overdueCustomers,
    required this.promisesDueToday,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final String promises = promisesDueToday == 1 ? 'promise' : 'promises';

    return Card(
      // clipBehavior keeps the tap ripple inside the rounded corners.
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Text(
                '$customersOwing',
                style: AppTextStyles.amountLarge.copyWith(
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Customers on Udhaar', style: AppTextStyles.bodyBold),
                    Text(
                      '$overdueCustomers overdue · '
                      '$promisesDueToday $promises due today',
                      style: AppTextStyles.small,
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
