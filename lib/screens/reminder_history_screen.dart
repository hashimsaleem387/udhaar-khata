import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../data/data_changes.dart';
import '../data/reminder_batch_repository.dart';
import '../data/reminder_repository.dart';
import '../models/customer.dart';
import '../models/reminder.dart';
import '../models/reminder_batch.dart';
import '../models/reminder_item.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/empty_state.dart';
import '../widgets/reminder_tile.dart';
import 'new_reminder_screen.dart';
import 'send_queue_screen.dart';

/// Proof of every reminder: when, how (WhatsApp/SMS), the exact message,
/// and whether it was sent. For all customers (with the bulk runs, which
/// can be resumed if paused), or for one customer.
class ReminderHistoryScreen extends StatefulWidget {
  /// Only this customer's reminders, or null for everyone.
  final Customer? customer;

  const ReminderHistoryScreen({super.key, this.customer});

  @override
  State<ReminderHistoryScreen> createState() => _ReminderHistoryScreenState();
}

class _ReminderHistoryScreenState extends State<ReminderHistoryScreen> {
  List<ReminderItem> _items = [];
  List<ReminderBatch> _batches = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    DataChanges.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    DataChanges.instance.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final int? customerId = widget.customer?.id;
      final List<ReminderItem> items = await ReminderRepository.instance
          .history(customerId: customerId);
      final List<ReminderBatch> batches = customerId == null
          ? await ReminderBatchRepository.instance.recentBatches()
          : const [];
      if (!mounted) return;
      setState(() {
        _items = items;
        _batches = batches;
        _loading = false;
      });
    } catch (error, stack) {
      logError('Could not load history', error, stack);
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resume(ReminderBatch batch) async {
    final List<ReminderItem> open = await ReminderBatchRepository.instance
        .openItems(batch.id!);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => SendQueueScreen(
          title: 'Bulk: ${batch.source}',
          items: open,
          alreadySent: batch.sentCount,
          total: batch.totalCount,
        ),
      ),
    );
  }

  /// A planned single reminder can be cancelled before its time.
  Future<void> _cancel(Reminder reminder) async {
    final bool sure = await showConfirmDialog(
      context,
      title: 'Cancel this reminder?',
      message: 'It will not come at its time.',
      confirmText: 'Cancel reminder',
      isDanger: true,
    );
    if (sure) await ReminderRepository.instance.cancelReminder(reminder);
  }

  @override
  Widget build(BuildContext context) {
    final Customer? customer = widget.customer;
    return Scaffold(
      appBar: AppBar(
        title: Text(customer == null ? 'Reminder history' : customer.name),
      ),
      // On one customer's history: write them a reminder straight away.
      floatingActionButton: customer == null || customer.isArchived
          ? null
          : FloatingActionButton.extended(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (context) => NewReminderScreen(customer: customer),
                ),
              ),
              icon: const Icon(Icons.edit_note),
              label: const Text('New reminder'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty && _batches.isEmpty
          ? const EmptyState(
              icon: Icons.history,
              title: 'No reminders yet',
              message: 'Reminders you send or plan will be listed here.',
            )
          : ListView(
              children: [
                if (_batches.isNotEmpty) ...[
                  _heading('Bulk runs'),
                  for (final ReminderBatch b in _batches) _batchTile(b),
                  const Divider(),
                ],
                _heading('Reminders'),
                for (final ReminderItem item in _items)
                  ReminderTile(
                    item: item,
                    showCustomer: customer == null,
                    trailing:
                        item.reminder.kind == ReminderKind.manual &&
                            item.reminder.status == ReminderStatus.scheduled
                        ? IconButton(
                            icon: const Icon(Icons.cancel_outlined),
                            tooltip: 'Cancel',
                            onPressed: () => _cancel(item.reminder),
                          )
                        : null,
                  ),
              ],
            ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.md,
      AppSpacing.md,
      AppSpacing.xs,
    ),
    child: Text(text, style: AppTextStyles.label),
  );

  Widget _batchTile(ReminderBatch b) {
    return ListTile(
      leading: const Icon(Icons.groups_outlined),
      title: Text(b.source),
      subtitle: Text(
        '${formatDateTime(b.createdAt)} · ${b.channel.label} · '
        '${b.sentCount} / ${b.totalCount} sent',
      ),
      trailing: b.isFinished
          ? const Icon(Icons.check)
          : TextButton(
              onPressed: () => _resume(b),
              child: const Text('Resume'),
            ),
    );
  }
}
