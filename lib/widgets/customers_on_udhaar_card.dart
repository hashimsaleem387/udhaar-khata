import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';

/// The second card on the home screen: three small colourful tiles.
/// Counts are not secret, so they are always visible (no eye).
///
///   [ (icon) 7      ] [ (icon) 2   ] [ (icon) 1        ]
///   [ On udhaar     ] [ Overdue    ] [ Promises today  ]
class CustomersOnUdhaarCard extends StatelessWidget {
  final int customersOwing;
  final int overdueCustomers;
  final int promisesDueToday;

  /// What tapping a tile does. Null = not tappable.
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
    return Semantics(
      label:
          'Customers on Udhaar: $customersOwing. $overdueCustomers overdue. '
          '$promisesDueToday promises due today.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _StatTile(
              icon: Icons.people_alt_outlined,
              count: customersOwing,
              label: 'On udhaar',
              color: AppColors.primary,
              onTap: onTap,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _StatTile(
              icon: Icons.schedule,
              count: overdueCustomers,
              label: 'Overdue',
              color: AppColors.gave,
              onTap: onTap,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _StatTile(
              icon: Icons.handshake_outlined,
              count: promisesDueToday,
              label: 'Promises today',
              color: AppColors.brokenPromise,
              onTap: onTap,
            ),
          ),
        ],
      ),
    );
  }
}

/// One small tile: a tinted icon, a big number and a short label.
class _StatTile extends StatelessWidget {
  final IconData icon;
  final int count;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _StatTile({
    required this.icon,
    required this.count,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(AppSpacing.radiusCard);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: radius,
        border: AppColors.isDark ? Border.all(color: AppColors.border) : null,
        boxShadow: AppColors.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm + 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The icon in a soft circle, then the number beside it.
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 16, color: color),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // FittedBox: a big number shrinks instead of overflowing.
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '$count',
                          style: AppTextStyles.amountLarge.copyWith(
                            color: count == 0 ? AppColors.textSecondary : color,
                            fontSize: 24,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: AppTextStyles.small,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
