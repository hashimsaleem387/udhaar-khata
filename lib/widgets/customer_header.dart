import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/customer.dart';
import '../models/scores.dart';
import '../services/customer_status.dart';
import 'customer_avatar.dart';
import 'masked_amount.dart';
import 'status_badge.dart';
import 'total_outstanding_card.dart';
import 'trust_badge.dart';

/// The top of a customer's khata:
///
///   (ZK)  Zahid Khan
///         0300-1234567
///   [Overdue] [B · 72]
///   ┌──────────────────────────────┐
///   │ You will get        Rs 12,400 │
///   └──────────────────────────────┘
///
/// Built to fit a small phone with big text: the name may take two
/// lines, the badges wrap to a new line instead of being cut off, and
/// the balance has a full-width row of its own (it shrinks to fit
/// rather than squeezing the name).
class CustomerSummary extends StatelessWidget {
  final Customer customer;
  final CustomerStatus status;

  /// Trust tier and score; null while loading or when not known.
  final TrustScore? trust;

  /// Tapping the trust badge (opens the analytics).
  final VoidCallback? onTrustTap;

  /// The privacy id the balance follows.
  final String privacyId;

  const CustomerSummary({
    super.key,
    required this.customer,
    required this.status,
    required this.privacyId,
    this.trust,
    this.onTrustTap,
  });

  @override
  Widget build(BuildContext context) {
    final String? phone = customer.phone;
    final String balanceLabel = customer.owesMoney
        ? 'You will get'
        : customer.hasAdvance
        ? 'Advance (you will give)'
        : 'Settled';
    final Color balanceColor = customer.owesMoney
        ? AppColors.gaveOnHero
        : AppColors.gotOnHero;
    final TrustScore? trust = this.trust;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CustomerAvatar(customer: customer, radius: 28, hero: true),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer.name,
                    style: AppTextStyles.heading,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (phone != null)
                    Text(
                      PakistaniPhone.display(phone),
                      style: AppTextStyles.small,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // Wrap = the badges move to a new line when there is no room.
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            StatusBadge(status: status),
            if (trust != null)
              GestureDetector(
                onTap: onTrustTap,
                child: TrustBadge(trust: trust, showScore: true),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // The balance on the teal gradient: the most important number.
        HeroCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 4,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  balanceLabel,
                  style: AppTextStyles.label.copyWith(
                    color: AppColors.onHeroSoft,
                  ),
                  maxLines: 2,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              // `.abs()` removes the minus sign: an advance of -200 is
              // shown as "Rs 200" with the label "Advance".
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: MaskedAmount(
                    amountPaisa: customer.balancePaisa.abs(),
                    id: privacyId,
                    countUp: true,
                    style: AppTextStyles.amountLarge.copyWith(
                      color: balanceColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One button in an [ActionStrip].
class StripAction {
  final IconData icon;
  final String label;

  /// Null = faded and not tappable (e.g. no phone number).
  final VoidCallback? onPressed;

  const StripAction(this.icon, this.label, this.onPressed);
}

/// A row of icon buttons with a word under each: Call · WhatsApp · SMS…
///
/// Every button gets the same width, and a word that doesn't fit
/// SHRINKS a little instead of breaking ("WhatsAp p").
class ActionStrip extends StatelessWidget {
  final List<StripAction> actions;

  const ActionStrip({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final StripAction a in actions)
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: a.onPressed,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                child: ConstrainedBox(
                  // At least 48dp tall: easy to hit with a thumb.
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                      horizontal: 2,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Faded when it can't be used (e.g. no phone).
                        Icon(
                          a.icon,
                          color: a.onPressed == null
                              ? AppColors.textSecondary.withValues(alpha: 0.4)
                              : AppColors.primary,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            a.label,
                            style: AppTextStyles.small,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
