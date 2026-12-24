import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../data/auto_reminder_repository.dart';
import '../data/data_changes.dart';
import '../data/reminder_repository.dart';
import '../models/reminder_item.dart';
import '../services/reminder_delivery.dart';
import '../widgets/empty_state.dart';
import '../widgets/reminder_tile.dart';
import 'send_queue_screen.dart';
import '../widgets/try_or_tell.dart';
import '../core/utils/save_problem.dart';
import '../widgets/load_failed.dart';

/// "Due today": the reminders waiting for you to press Send. That is
/// today's automatic reminders (before due, due date, overdue), plus any
/// promise or single reminder whose time has come.
///
/// Send them one by one with the queue, or one at a time from the list.
class DueTodayScreen extends StatefulWidget {
  const DueTodayScreen({super.key});

  @override
  State<DueTodayScreen> createState() => _DueTodayScreenState();
}

class _DueTodayScreenState extends State<DueTodayScreen> {
  List<ReminderItem> _items = [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    DataChanges.instance.addListener(_load);
    _planAndLoad();
  }

  @override
  void dispose() {
    DataChanges.instance.removeListener(_load);
    super.dispose();
  }

  /// Makes sure today's automatic reminders exist, then loads the list.
  Future<void> _planAndLoad() async {
    try {
      await AutoReminderRepository.instance.planToday();
    } catch (error, stack) {
      logError('Could not plan reminders', error, stack);
    }
    await _load();
  }

  Future<void> _load() async {
    try {
      final List<ReminderItem> items = await ReminderRepository.instance
          .dueQueue(DateTime.now());
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _failed = false;
      });
    } catch (error, stack) {
      logError('Could not load due reminders', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _startQueue() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) =>
            SendQueueScreen(title: 'Due today', items: _items),
      ),
    );
    await _load();
  }

  Future<void> _sendOne(ReminderItem item) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      if (await sendSavedReminder(item.reminder, item.customer)) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not open ${item.reminder.channel.label}.'),
        ),
      );
    } catch (error, stack) {
      // No Retry: the message may already be open in WhatsApp.
      logError('Could not note the reminder', error, stack);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            saveProblem(error, 'Could not note this reminder as sent.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Due today')),
      body: _buildBody(),
      bottomNavigationBar: _items.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: ElevatedButton.icon(
                  onPressed: _startQueue,
                  icon: const Icon(Icons.send),
                  label: Text('Send one by one (${_items.length})'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return LoadFailed(title: 'Could not load reminders', onRetry: _load);
    }
    if (_items.isEmpty) {
      return const EmptyState(
        icon: Icons.task_alt,
        title: 'Nothing to send today',
        message:
            'Reminders show up here on their day: before the due date, on '
            'it, and every few days when overdue.',
      );
    }
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            0,
          ),
          child: Text(
            'Each one opens WhatsApp or SMS with the message ready; you '
            'press Send.',
            style: AppTextStyles.small,
          ),
        ),
        for (final ReminderItem item in _items)
          ReminderTile(
            item: item,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.send),
                  tooltip: 'Send',
                  onPressed: () => _sendOne(item),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Skip',
                  onPressed: () => tryOrTell(
                    ScaffoldMessenger.of(context),
                    () =>
                        ReminderRepository.instance.markSkipped(item.reminder),
                    problem: 'Could not skip. Please try again.',
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
