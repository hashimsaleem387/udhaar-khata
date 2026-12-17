import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/customer_transaction.dart';

/// One row in a customer's history: type, date, note and amount.
/// Long-pressing the row calls `onLongPress` (used to delete it).
class TransactionTile extends StatelessWidget {
  final CustomerTransaction transaction;
  final VoidCallback onLongPress;

  const TransactionTile({
    super.key,
    required this.transaction,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final bool isGave = transaction.type == TransactionType.gave;
    final Color color = isGave ? AppColors.gave : AppColors.got;
    final String? note = transaction.note;

    return ListTile(
      // Arrow up = goods/money went out (udhaar).
      // Arrow down = money came in (payment).
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(
          isGave ? Icons.arrow_upward : Icons.arrow_downward,
          color: color,
        ),
      ),
      title: Text(transaction.type.label, style: AppTextStyles.bodyBold),
      // Date, and the note on a second line if there is one.
      subtitle: Text(
        note == null
            ? formatDate(transaction.date)
            : '${formatDate(transaction.date)}\n$note',
        style: AppTextStyles.small,
      ),
      isThreeLine: note != null,
      trailing: Text(
        formatRupees(transaction.amount),
        style: AppTextStyles.amount.copyWith(color: color),
      ),
      onLongPress: onLongPress,
    );
  }
}
