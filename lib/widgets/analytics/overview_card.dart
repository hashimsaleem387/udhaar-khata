import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../services/analytics_service.dart';
import '../../services/privacy_controller.dart';
import '../masked_amount.dart';

/// The big numbers (D1): outstanding, overdue, at risk, given vs
/// collected, collection efficiency, days to recover, forecast. All
/// amounts hide behind ONE eye (next to "Total outstanding").
class OverviewCard extends StatelessWidget {
  final AnalyticsReport report;

  const OverviewCard({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final double? efficiency = report.collectionEfficiency;
    final double? recover = report.avgDaysToRecover;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total outstanding', style: AppTextStyles.label),
            MaskedAmount(
              amountPaisa: report.totalOutstandingPaisa,
              id: PrivacyController.analyticsId,
              style: AppTextStyles.amountLarge.copyWith(color: AppColors.gave),
            ),
            const SizedBox(height: AppSpacing.sm),
            _grid([
              _Stat.money('Overdue', report.overduePaisa, AppColors.gave),
              _Stat.money(
                'At risk',
                report.atRiskPaisa,
                AppColors.gave,
                hint: '90+ days, or tier D/E',
              ),
              _Stat.money('Udhaar given', report.givenPaisa, null),
              _Stat.money('Collected', report.collectedPaisa, AppColors.got),
              _Stat.money(
                'Net change',
                report.netChangePaisa,
                report.netChangePaisa > 0 ? AppColors.gave : AppColors.got,
                hint: report.netChangePaisa > 0
                    ? 'Dues went up'
                    : 'Dues went down',
                signed: true,
              ),
              _Stat.text(
                'Collection rate',
                efficiency == null ? '-' : '${efficiency.round()}%',
                hint: 'Collected ÷ (dues at start + new udhaar)',
              ),
              _Stat.text(
                'Days to get paid back',
                recover == null ? '-' : '${recover.round()} days',
                hint: 'Average, for udhaar paid off in this period',
              ),
              _Stat.money('Written off', report.writtenOffPaisa, null),
              _Stat.money(
                'Expected in 7 days',
                report.forecast7Paisa,
                null,
                hint: 'Promises × how often they are kept',
              ),
              _Stat.money('Expected in 30 days', report.forecast30Paisa, null),
            ]),
            if (report.concentrationWarning) ...[
              const SizedBox(height: AppSpacing.sm),
              _warning(
                'Top 5 customers hold ${(report.top5Share * 100).round()}% '
                'of all udhaar. If one of them stops paying, it hurts a lot.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Two stats per row.
  Widget _grid(List<_Stat> stats) {
    return Column(
      children: [
        for (int i = 0; i < stats.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: stats[i]),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: i + 1 < stats.length ? stats[i + 1] : const SizedBox(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _warning(String text) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.dueSoon.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber, color: AppColors.dueSoon),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: AppTextStyles.small)),
        ],
      ),
    );
  }
}

/// One small number with its name, and an optional hint under it.
class _Stat extends StatelessWidget {
  final String label;
  final int? paisa;
  final String? value;
  final Color? color;
  final String? hint;
  final bool signed;

  const _Stat.money(
    this.label,
    int this.paisa,
    this.color, {
    this.hint,
    this.signed = false,
  }) : value = null;

  const _Stat.text(this.label, String this.value, {this.hint})
    : paisa = null,
      color = null,
      signed = false;

  @override
  Widget build(BuildContext context) {
    final int? paisa = this.paisa;
    final String? hint = this.hint;
    final TextStyle style = AppTextStyles.bodyBold.copyWith(color: color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.small),
        if (paisa == null)
          Text(value!, style: style)
        else
          MaskedAmount(
            // Net change: "+Rs 2,000" / "−Rs 700".
            amountPaisa: paisa.abs(),
            id: PrivacyController.analyticsId,
            showEye: false,
            prefix: signed ? (paisa > 0 ? '+' : (paisa < 0 ? '−' : '')) : '',
            style: style,
          ),
        if (hint != null)
          Text(hint, style: AppTextStyles.small.copyWith(fontSize: 11)),
      ],
    );
  }
}
