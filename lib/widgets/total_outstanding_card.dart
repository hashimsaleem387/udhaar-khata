import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../services/privacy_controller.dart';
import 'masked_amount.dart';

/// The top card on the home screen, on a teal gradient:
///
///   [wallet] Total udhaar outstanding
///   Rs 1,12,000                 (rolls up when shown)
///   [! Overdue Rs 23,400]
///
/// Both amounts hide and show with the app bar eye.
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
    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.account_balance_wallet_outlined,
                color: AppColors.onHeroSoft,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Total udhaar outstanding',
                  style: AppTextStyles.label.copyWith(
                    color: AppColors.onHeroSoft,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          MaskedAmount(
            amountPaisa: totalPaisa,
            id: PrivacyController.totalId,
            countUp: true,
            style: AppTextStyles.amountLarge.copyWith(
              color: AppColors.onHero,
              fontSize: 34,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          // The overdue part, in a soft chip.
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The same icon either way, so a hidden card doesn't give
                // away whether anything is overdue.
                const Icon(
                  Icons.schedule,
                  size: 16,
                  color: AppColors.gaveOnHero,
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: MaskedAmount(
                    amountPaisa: overduePaisa,
                    id: PrivacyController.totalId,
                    prefix: 'Overdue: ',
                    style: AppTextStyles.small.copyWith(
                      color: AppColors.onHero,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A card on the teal gradient, used for the most important number on
/// a screen (Home total, a customer's balance).
class HeroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const HeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md + 4),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      // Clip: the circles stay inside the rounded corners.
      clipBehavior: Clip.antiAlias,
      padding: padding,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFF00695C,
            ).withValues(alpha: AppColors.isDark ? 0 : 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      // Two soft see-through circles in the corner, for a bit of depth.
      // They are painted behind the content and never take any space.
      child: CustomPaint(painter: const _HeroBubbles(), child: child),
    );
  }
}

/// Paints two faint white circles near the top-right corner.
class _HeroBubbles extends CustomPainter {
  const _HeroBubbles();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = const Color(0x14FFFFFF);
    canvas.drawCircle(Offset(size.width - 10, -6), 64, paint);
    canvas.drawCircle(Offset(size.width - 70, size.height + 20), 40, paint);
  }

  @override
  bool shouldRepaint(_HeroBubbles old) => false;
}
