import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';

/// The friendly line at the top of Home:
///
///   Assalam o Alaikum                     [ 📅 22 Dec ]
///   Kohasar Mart
class HomeGreeting extends StatelessWidget {
  final String shopName;

  /// Today (passed in, so tests can fix the date).
  final DateTime today;

  const HomeGreeting({super.key, required this.shopName, required this.today});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Assalam o Alaikum', style: AppTextStyles.small),
              Text(
                shopName.trim().isEmpty ? 'Your shop' : shopName.trim(),
                style: AppTextStyles.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // Today's date in a soft teal pill. Flexible + FittedBox: with very
        // big text it shrinks instead of running off the screen.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + 2,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.today_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    formatDate(today),
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.primary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
