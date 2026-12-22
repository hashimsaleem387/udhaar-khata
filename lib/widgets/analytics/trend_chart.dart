import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/theme/chart_colors.dart';
import '../../core/utils/date_format.dart';
import '../../services/analytics_service.dart';
import '../../services/privacy_controller.dart';
import '../masked_amount.dart';

/// Udhaar given vs collected per month, as pairs of bars. Tap a month to
/// see its two amounts under the chart (they follow the Analytics eye).
class TrendCard extends StatefulWidget {
  final List<MonthTotals> months;

  const TrendCard({super.key, required this.months});

  @override
  State<TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<TrendCard> {
  /// The month tapped (starts on the latest).
  late int _selected = widget.months.length - 1;

  @override
  void didUpdateWidget(TrendCard old) {
    super.didUpdateWidget(old);
    if (_selected >= widget.months.length) {
      _selected = widget.months.length - 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<MonthTotals> months = widget.months;
    final MonthTotals? chosen = _selected < 0 ? null : months[_selected];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Given vs collected', style: AppTextStyles.bodyBold),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                _Key(color: ChartColors.given, label: 'Udhaar given'),
                SizedBox(width: AppSpacing.md),
                _Key(color: ChartColors.collected, label: 'Collected'),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: 160,
              child: LayoutBuilder(
                builder: (context, size) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // The whole column of a month is the tap target.
                  onTapDown: (details) {
                    if (months.isEmpty) return;
                    final int index =
                        (details.localPosition.dx /
                                (size.maxWidth / months.length))
                            .floor()
                            .clamp(0, months.length - 1);
                    setState(() => _selected = index);
                  },
                  child: CustomPaint(
                    size: Size(size.maxWidth, 160),
                    painter: _TrendPainter(months, _selected),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                for (int i = 0; i < months.length; i++)
                  Expanded(
                    child: Text(
                      _monthShort(months[i].month),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.small.copyWith(
                        fontWeight: i == _selected ? FontWeight.w700 : null,
                        color: i == _selected ? AppColors.textPrimary : null,
                      ),
                    ),
                  ),
              ],
            ),
            if (chosen != null) ...[
              const Divider(height: AppSpacing.lg),
              Text(
                '${_monthShort(chosen.month)} ${chosen.month.year}',
                style: AppTextStyles.label,
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  _Key(color: ChartColors.given, label: 'Given '),
                  MaskedAmount(
                    amountPaisa: chosen.givenPaisa,
                    id: PrivacyController.analyticsId,
                    style: AppTextStyles.bodyBold,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  _Key(color: ChartColors.collected, label: 'Collected '),
                  MaskedAmount(
                    amountPaisa: chosen.collectedPaisa,
                    id: PrivacyController.analyticsId,
                    style: AppTextStyles.bodyBold,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _monthShort(DateTime month) => formatDate(month).split(' ')[1];

/// A small colour square with its name (the legend).
class _Key extends StatelessWidget {
  final Color color;
  final String label;

  const _Key({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: AppTextStyles.small),
      ],
    );
  }
}

/// Draws the bars. No amounts are written on the chart, so it is safe
/// to show even while amounts are hidden; heights only compare months.
class _TrendPainter extends CustomPainter {
  final List<MonthTotals> months;
  final int selected;

  /// Light or dark look when drawn (a switch must redraw the bars).
  final bool dark = AppColors.isDark;

  _TrendPainter(this.months, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;
    final int top = months.fold(
      0,
      (m, t) => math.max(m, math.max(t.givenPaisa, t.collectedPaisa)),
    );
    final double slot = size.width / months.length;
    // Bars are at most 24px thick, with a 2px gap between the pair.
    final double bar = math.min(24, (slot - 12) / 2);
    final double baseline = size.height - 1;

    // A faint highlight behind the tapped month.
    if (selected >= 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(slot * selected + 2, 0, slot - 4, size.height),
          const Radius.circular(6),
        ),
        Paint()..color = AppColors.segmentBg,
      );
    }
    // One recessive baseline.
    canvas.drawLine(
      Offset(0, baseline),
      Offset(size.width, baseline),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1,
    );
    if (top == 0) return;

    void drawBar(double left, int value, Color color) {
      if (value <= 0) return;
      final double height = math.max(2, (size.height - 8) * value / top);
      canvas.drawRRect(
        // Rounded at the top (the data end), square at the baseline.
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, baseline - height, bar, height),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        Paint()..color = color,
      );
    }

    for (int i = 0; i < months.length; i++) {
      final double center = slot * i + slot / 2;
      drawBar(center - bar - 1, months[i].givenPaisa, ChartColors.given);
      drawBar(center + 1, months[i].collectedPaisa, ChartColors.collected);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.months != months || old.selected != selected || old.dark != dark;
}
