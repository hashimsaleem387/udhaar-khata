import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../data/khata_merge.dart';

/// The same khata counted in different places, side by side:
///
///                 Before     After
///   Customers        120       120
///   Entries         1840      1840
///   Total balance  Rs 5,600  Rs 5,600
///
/// A number that differs from the first column is red.
class KhataCompareTable extends StatelessWidget {
  final Map<String, KhataTotals?> columns;

  const KhataCompareTable({super.key, required this.columns});

  @override
  Widget build(BuildContext context) {
    final KhataTotals? first = columns.values.first;
    TableRow row(String label, String Function(KhataTotals) text) {
      return TableRow(
        children: [
          _cell(Text(label, style: AppTextStyles.small)),
          for (final KhataTotals? t in columns.values)
            _cell(
              t == null
                  ? const SizedBox.shrink()
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        text(t),
                        style: AppTextStyles.bodyBold.copyWith(
                          color: first != null && text(t) != text(first)
                              ? AppColors.gave
                              : null,
                        ),
                      ),
                    ),
              end: true,
            ),
        ],
      );
    }

    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          children: [
            const SizedBox.shrink(),
            for (final String title in columns.keys)
              _cell(
                Text(
                  title,
                  style: AppTextStyles.label,
                  textAlign: TextAlign.end,
                ),
                end: true,
              ),
          ],
        ),
        row('Customers', (t) => '${t.customers}'),
        row('Entries', (t) => '${t.entries}'),
        row('Total balance', (t) => formatMoney(t.balancePaisa)),
      ],
    );
  }

  Widget _cell(Widget child, {bool end = false}) => Padding(
    padding: const EdgeInsets.symmetric(
      vertical: AppSpacing.xs,
      horizontal: AppSpacing.xs,
    ),
    child: Align(
      alignment: end ? Alignment.centerRight : Alignment.centerLeft,
      child: child,
    ),
  );
}
