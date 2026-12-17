import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';

/// The card at the top of the home screen:
/// "You will get Rs X" and "from N customers".
class SummaryCard extends StatelessWidget {
  /// Total udhaar of all customers who owe money, in rupees.
  final int total;

  /// How many customers owe money.
  final int customersOwing;

  const SummaryCard({
    super.key,
    required this.total,
    required this.customersOwing,
  });

  @override
  Widget build(BuildContext context) {
    // "1 customer" but "2 customers".
    final String people = customersOwing == 1 ? 'customer' : 'customers';

    // Card colour and rounded corners come from AppTheme automatically.
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          // Text on the left, amount on the right.
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('You will get', style: AppTextStyles.body),
                Text(
                  'from $customersOwing $people',
                  style: AppTextStyles.small,
                ),
              ],
            ),
            Text(
              formatRupees(total),
              style: AppTextStyles.amountLarge.copyWith(color: AppColors.gave),
            ),
          ],
        ),
      ),
    );
  }
}
