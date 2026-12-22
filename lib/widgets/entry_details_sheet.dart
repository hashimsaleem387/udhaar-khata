import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../data/sync_store.dart';
import '../models/entry_item.dart';
import '../models/entry_version.dart';
import '../models/ledger_entry.dart';
import '../services/entry_history.dart';
import '../services/sync/shop_sync.dart';
import 'masked_amount.dart';

/// What the person chose in the entry sheet.
enum EntryAction { edit, delete }

/// Opens the details of one entry: amount, items, who added it, its
/// full history (who changed what, old value → new value), and the Edit
/// and Delete buttons.
Future<EntryAction?> showEntryDetails(
  BuildContext context, {
  required LedgerEntry entry,
  required String privacyId,
  bool canEdit = true,
}) {
  return showModalBottomSheet<EntryAction>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.95,
      builder: (context, scroll) => _EntryDetails(
        entry: entry,
        privacyId: privacyId,
        canEdit: canEdit,
        scroll: scroll,
      ),
    ),
  );
}

/// "by Bhai", "by you", or "" when it is not known (made before sync).
String byWho(String? uid) {
  final String? name = ShopSync.instance.nameFor(uid);
  return name == null ? '' : 'by $name';
}

class _EntryDetails extends StatefulWidget {
  final LedgerEntry entry;
  final String privacyId;
  final bool canEdit;
  final ScrollController scroll;

  const _EntryDetails({
    required this.entry,
    required this.privacyId,
    required this.canEdit,
    required this.scroll,
  });

  @override
  State<_EntryDetails> createState() => _EntryDetailsState();
}

class _EntryDetailsState extends State<_EntryDetails> {
  List<HistoryStep>? _history;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final String? uid = widget.entry.uid;
    List<EntryVersion> versions = const [];
    if (uid != null) {
      try {
        versions = await SyncStore.instance.history(uid);
      } catch (error, stack) {
        logError('Could not load history', error, stack);
      }
    }
    if (mounted) setState(() => _history = describeHistory(versions));
  }

  @override
  Widget build(BuildContext context) {
    final LedgerEntry entry = widget.entry;
    final Color color = entry.type == EntryType.writeOff
        ? AppColors.textSecondary
        : entry.increasesDue
        ? AppColors.gave
        : AppColors.got;
    final DateTime? due = entry.dueDate;

    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.lg,
      ),
      children: [
        Text(entry.type.label, style: AppTextStyles.label),
        const SizedBox(height: AppSpacing.xs),
        MaskedAmount(
          amountPaisa: entry.amountPaisa.abs(),
          id: widget.privacyId,
          style: AppTextStyles.amountLarge.copyWith(color: color),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          [
            isUnknownTime(entry.createdAt)
                ? formatDate(entry.createdAt)
                : formatDateTime(entry.createdAt),
            if (due != null) 'due ${formatDate(due)}',
          ].join(' · '),
          style: AppTextStyles.small,
        ),
        if (entry.createdBy != null)
          Text(
            'Added ${byWho(entry.createdBy)}'
            '${entry.updatedBy != null && entry.updatedBy != entry.createdBy ? ' · last changed ${byWho(entry.updatedBy)}' : ''}',
            style: AppTextStyles.small,
          ),
        if ((entry.note ?? '').isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(entry.note!, style: AppTextStyles.body),
        ],
        if (entry.isItemized) ...[
          const SizedBox(height: AppSpacing.md),
          ItemsTable(items: entry.items, privacyId: widget.privacyId),
        ],
        if (widget.canEdit) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => Navigator.pop(context, EntryAction.edit),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: AppColors.gave,
                  ),
                  onPressed: () => Navigator.pop(context, EntryAction.delete),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Text('History', style: AppTextStyles.bodyBold),
        const SizedBox(height: AppSpacing.sm),
        ..._buildHistory(),
      ],
    );
  }

  List<Widget> _buildHistory() {
    final List<HistoryStep>? history = _history;
    if (history == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (history.isEmpty) {
      return [Text('No history saved yet.', style: AppTextStyles.small)];
    }
    // Newest first.
    final List<HistoryStep> steps = history.reversed.toList();
    return [
      for (int i = 0; i < steps.length; i++)
        _HistoryTile(step: steps[i], isLast: i == steps.length - 1),
    ];
  }
}

class _HistoryTile extends StatelessWidget {
  final HistoryStep step;
  final bool isLast;

  const _HistoryTile({required this.step, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final String who = byWho(step.version.authorUid);
    final Color dot = switch (step.action) {
      'Deleted' => AppColors.gave,
      'Restored' || 'Added' => AppColors.got,
      _ => AppColors.primary,
    };
    // A dot and a line on the left, like a timeline.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 2, color: AppColors.divider),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [step.action, if (who.isNotEmpty) who].join(' '),
                    style: AppTextStyles.bodyBold,
                  ),
                  Text(
                    formatDateTime(step.version.at),
                    style: AppTextStyles.small,
                  ),
                  for (final String line in step.changes)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(line, style: AppTextStyles.body),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The items of an itemized udhaar as a small table:
/// "Ghee 2kg ........ Rs 1,200", with the total at the bottom.
class ItemsTable extends StatelessWidget {
  final List<EntryItem> items;
  final String privacyId;

  const ItemsTable({super.key, required this.items, required this.privacyId});

  @override
  Widget build(BuildContext context) {
    final int total = items.fold(0, (sum, i) => sum + i.pricePaisa);
    Widget row(String text, int paisa, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              text,
              style: bold ? AppTextStyles.bodyBold : AppTextStyles.body,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          MaskedAmount(
            amountPaisa: paisa,
            id: privacyId,
            style: bold ? AppTextStyles.amount : AppTextStyles.body,
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + 4),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        children: [
          for (final EntryItem item in items) row(item.text, item.pricePaisa),
          const Divider(height: AppSpacing.md),
          row('Total (${items.length} items)', total, bold: true),
        ],
      ),
    );
  }
}
