import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../models/ledger_entry.dart';
import 'entry_details_sheet.dart';
import 'masked_amount.dart';

/// One row in a customer's timeline: type, time, note, the amount, and
/// what they owed right after it ("Balance Rs 2,400").
///
/// The day itself is shown in the heading above the rows, so the row only
/// shows the time. Tapping (or long-pressing) calls `onTap`, which opens
/// Edit / Delete.
class LedgerEntryTile extends StatelessWidget {
  final LedgerEntry entry;

  /// What the customer owed after this entry, in paisa.
  final int balanceAfterPaisa;

  /// The privacy id the amounts follow (the customer's), so all of a
  /// customer's amounts show and hide together with one eye.
  final String privacyId;

  final VoidCallback onTap;

  const LedgerEntryTile({
    super.key,
    required this.entry,
    required this.balanceAfterPaisa,
    required this.privacyId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Red when it adds to what they owe, green when it takes away.
    // A write-off (bad debt) is grey: no money really came in.
    final bool increases = entry.increasesDue;
    final Color color = entry.type == EntryType.writeOff
        ? AppColors.textSecondary
        : increases
        ? AppColors.gave
        : AppColors.got;
    final String? note = entry.note;

    // Time (if known), "edited" if it was changed, and the due date.
    final DateTime? due = entry.dueDate;
    final String details = [
      if (!isUnknownTime(entry.createdAt)) formatTime(entry.createdAt),
      if (entry.editedAt != null) 'edited',
      if (byWho(entry.createdBy).isNotEmpty) 'added ${byWho(entry.createdBy)}',
      if (due != null) 'due ${formatDate(due)}',
    ].join(' · ');

    // The details line, and the note on its own line if there is one.
    final String subtitle = [
      if (details.isNotEmpty) details,
      // `?note` = put it in the list only if it is not null.
      ?note,
    ].join('\n');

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
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, style: AppTextStyles.small),
      // No eyes here: the eye in the customer's header controls them.
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          MaskedAmount(
            amountPaisa: entry.amountPaisa.abs(),
            id: privacyId,
            showEye: false,
            style: AppTextStyles.amount.copyWith(color: color),
          ),
          MaskedAmount(
            // An advance shows as "Advance Rs 200".
            prefix: balanceAfterPaisa < 0 ? 'Advance ' : 'Balance ',
            amountPaisa: balanceAfterPaisa.abs(),
            id: privacyId,
            showEye: false,
            style: AppTextStyles.small,
          ),
        ],
      ),
      onTap: onTap,
      onLongPress: onTap,
    );
  }
}
