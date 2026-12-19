import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/scores.dart';

/// A small badge with the trust tier letter ("A" … "E", or "New").
/// With `showScore`, it also shows the number: "B · 72".
class TrustBadge extends StatelessWidget {
  final TrustScore trust;
  final bool showScore;

  const TrustBadge({super.key, required this.trust, this.showScore = false});

  /// Green for A/B, amber for C, red for D/E, grey for New.
  static Color colorOf(TrustTier? tier) {
    switch (tier) {
      case TrustTier.a:
      case TrustTier.b:
        return AppColors.got;
      case TrustTier.c:
        return AppColors.dueSoon;
      case TrustTier.d:
      case TrustTier.e:
        return AppColors.gave;
      case null:
        return AppColors.onTrack;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TrustTier? tier = trust.tier;
    final Color color = colorOf(tier);
    final String letter = tier?.letter ?? 'New';
    return Tooltip(
      message: 'Trust: ${trust.label}',
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          showScore && tier != null ? '$letter · ${trust.score}' : letter,
          style: AppTextStyles.small.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
