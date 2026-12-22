import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../models/entry_item.dart';
import '../models/ledger_entry.dart';
import 'entry_details_sheet.dart';
import 'masked_amount.dart';

/// One row in a customer's timeline: type, time, note, the amount, and
/// what they owed right after it ("Balance Rs 2,400").
///
/// The day itself is shown in the heading above the rows, so the row only
/// shows the time. Tapping (or long-pressing) calls `onTap`, which opens
/// Edit / Delete. An itemized udhaar shows "3 items: Ghee 2kg, ..." and
/// opens to list each item with its price.
class LedgerEntryTile extends StatefulWidget {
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
  State<LedgerEntryTile> createState() => _LedgerEntryTileState();
}

class _LedgerEntryTileState extends State<LedgerEntryTile> {
  /// Are the items shown?
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final LedgerEntry entry = widget.entry;
    // Red when it adds to what they owe, green when it takes away.
    // A write-off (bad debt) is grey: no money really came in.
    final bool increases = entry.increasesDue;
    final Color color = entry.type == EntryType.writeOff
        ? AppColors.textSecondary
        : increases
        ? AppColors.gave
        : AppColors.got;
    final String? note = entry.note;

    // Time (if known), "edited" if it was changed, who added it, and
    // the due date. Each is its own piece, so on a narrow screen a
    // whole piece moves to the next line ("due 27 Dec 2026" never
    // breaks in the middle).
    final DateTime? due = entry.dueDate;
    final List<String> details = [
      if (!isUnknownTime(entry.createdAt)) formatTime(entry.createdAt),
      if (entry.editedAt != null) 'edited',
      if (byWho(entry.createdBy).isNotEmpty) 'added ${byWho(entry.createdBy)}',
      if (due != null) 'due ${formatDate(due)}',
    ];

    return InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Arrow up = goods/money went out (udhaar).
            // Arrow down = money came in (payment).
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(
                increases ? Icons.arrow_upward : Icons.arrow_downward,
                color: color,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // "Udhaar given          Rs 1,200"
                  //                  Balance Rs 5,600
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          entry.type.label,
                          style: AppTextStyles.bodyBold,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      // The amounts shrink a little if they don't fit,
                      // instead of running off the screen.
                      // No eyes here: the app bar eye controls them.
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topRight,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              MaskedAmount(
                                amountPaisa: entry.amountPaisa.abs(),
                                id: widget.privacyId,
                                showEye: false,
                                style: AppTextStyles.amount.copyWith(
                                  color: color,
                                ),
                              ),
                              MaskedAmount(
                                // An advance shows as "Advance Rs 200".
                                prefix: widget.balanceAfterPaisa < 0
                                    ? 'Advance '
                                    : 'Balance ',
                                amountPaisa: widget.balanceAfterPaisa.abs(),
                                id: widget.privacyId,
                                showEye: false,
                                style: AppTextStyles.small,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  // "7:01 PM · edited · due 27 Dec 2026", full width.
                  if (details.isNotEmpty)
                    Wrap(
                      children: [
                        for (int i = 0; i < details.length; i++)
                          Text(
                            i == 0 ? details[i] : ' · ${details[i]}',
                            style: AppTextStyles.small,
                          ),
                      ],
                    ),
                  if (note != null && note.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(note, style: AppTextStyles.small),
                    ),
                  if (entry.isItemized) _itemsPart(entry.items),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "3 items: Ghee 2kg, Sugar…  ▾", and the list when opened.
  Widget _itemsPart(List<EntryItem> items) {
    final String count =
        '${items.length} ${items.length == 1 ? 'item' : 'items'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: ConstrainedBox(
            // A big enough target for a thumb.
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              children: [
                Icon(Icons.list_alt, size: 16, color: AppColors.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    _open ? count : '$count: ${EntryItem.namesOf(items)}',
                    style: AppTextStyles.small.copyWith(
                      color: AppColors.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
        // A short slide open/closed.
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Column(
                    children: [
                      for (final EntryItem item in items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  '• ${item.text}',
                                  style: AppTextStyles.small,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              MaskedAmount(
                                amountPaisa: item.pricePaisa,
                                id: widget.privacyId,
                                showEye: false,
                                style: AppTextStyles.small,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
