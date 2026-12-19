import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../models/ledger_entry.dart';
import 'masked_amount.dart';

/// One row in a customer's history: type, date, note and amount.
/// Long-pressing the row calls `onLongPress` (used to delete it).
class LedgerEntryTile extends StatelessWidget {
  final LedgerEntry entry;
  final VoidCallback onLongPress;

  /// The privacy id the amount follows (the customer's), so all of a
  /// customer's amounts show and hide together with one eye.
  final String privacyId;

  const LedgerEntryTile({
    super.key,
    required this.entry,
    required this.onLongPress,
    required this.privacyId,
  });

  @override
  Widget build(BuildContext context) {
    // Red when it adds to what they owe, green when it takes away.
    final bool increases = entry.increasesDue;
    final Color color = increases ? AppColors.gave : AppColors.got;
    final String? note = entry.note;

    // Date, "(edited)" if it was changed, and the due date for udhaar.
    final DateTime? due = entry.dueDate;
    final String dateLine = [
      formatDate(entry.createdAt),
      if (entry.editedAt != null) 'edited',
      if (due != null) 'due ${formatDate(due)}',
    ].join(' · ');

    return ListTile(
      // Arrow up = goods/money went out (udhaar).
      // Arrow down = money came in (payment).
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(
          increases ? Icons.arrow_upward : Icons.arrow_downward,
          color: color,
        ),
      ),
      title: Text(entry.type.label, style: AppTextStyles.bodyBold),
      // The date line, and the note on a second line if there is one.
      subtitle: Text(
        note == null ? dateLine : '$dateLine\n$note',
        style: AppTextStyles.small,
      ),
      isThreeLine: note != null,
      // No eye here: the eye in the customer's header controls it.
      trailing: MaskedAmount(
        amountPaisa: entry.amountPaisa.abs(),
        id: privacyId,
        showEye: false,
        style: AppTextStyles.amount.copyWith(color: color),
      ),
      onLongPress: onLongPress,
    );
  }
}
