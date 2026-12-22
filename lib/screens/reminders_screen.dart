import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../data/auto_reminder_repository.dart';
import '../data/data_changes.dart';
import '../data/reminder_repository.dart';
import '../models/reminder_item.dart';
import '../services/privacy_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/masked_amount.dart';
import 'bulk_due_settings_screen.dart';
import 'bulk_reminder_screen.dart';
import 'due_today_screen.dart';
import 'new_reminder_screen.dart';
import 'reminder_history_screen.dart';
import 'reminder_rules_screen.dart';
import 'templates_screen.dart';

/// The Reminders tab (Reminders Center): today's list at the top, then
/// bulk reminders, a single reminder, history, templates and the rules.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  int _dueCount = 0;
  int _duePaisa = 0;

  @override
  void initState() {
    super.initState();
    DataChanges.instance.addListener(_loadCount);
    _planAndCount();
  }

  @override
  void dispose() {
    DataChanges.instance.removeListener(_loadCount);
    super.dispose();
  }

  Future<void> _planAndCount() async {
    try {
      await AutoReminderRepository.instance.planToday();
    } catch (error, stack) {
      logError('Could not plan reminders', error, stack);
    }
    await _loadCount();
  }

  /// How many reminders wait in "Due today", and what those customers owe.
  Future<void> _loadCount() async {
    try {
      final List<ReminderItem> queue = await ReminderRepository.instance
          .dueQueue(DateTime.now());
      final Map<int, int> owed = {
        for (final item in queue) item.customer.id!: item.customer.balancePaisa,
      };
      if (!mounted) return;
      setState(() {
        _dueCount = queue.length;
        _duePaisa = owed.values.fold(0, (sum, p) => sum + p);
      });
    } catch (error, stack) {
      logError('Could not count due reminders', error, stack);
    }
  }

  void _open(Widget screen) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (context) => screen),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String subtitle, Widget screen) {
      return ListTile(
        leading: Icon(icon, color: AppColors.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(screen),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminders'),
        actions: const [PrivacyEyeButton()],
      ),
      body: ListView(
        children: [
          _buildDueCard(),
          tile(
            Icons.groups_outlined,
            'Bulk reminders',
            'Remind many customers, one by one',
            const BulkReminderScreen(),
          ),
          tile(
            Icons.edit_note,
            'New reminder',
            'Write to one customer, now or later',
            const NewReminderScreen(),
          ),
          tile(
            Icons.history,
            'History',
            'Every reminder sent, and paused bulk runs',
            const ReminderHistoryScreen(),
          ),
          const Divider(),
          tile(
            Icons.message_outlined,
            'Message templates',
            'Friendly, firm and final messages',
            const TemplatesScreen(),
          ),
          tile(
            Icons.rule,
            'Reminder rules',
            'When to remind, quiet hours, daily list time',
            const ReminderRulesScreen(),
          ),
          tile(
            Icons.event_repeat,
            'Due settings for many',
            'Days to pay or reminders on/off for many customers',
            const BulkDueSettingsScreen(),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              'The app never sends anything by itself: each reminder opens '
              'WhatsApp or SMS with the message ready, and you press Send.',
              style: AppTextStyles.small,
            ),
          ),
        ],
      ),
    );
  }

  /// The "Due today" card at the top.
  Widget _buildDueCard() {
    return Card(
      margin: const EdgeInsets.all(AppSpacing.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        onTap: () => _open(const DueTodayScreen()),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                size: 36,
                color: AppColors.primary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Due today', style: AppTextStyles.label),
                    Text(
                      _dueCount == 0
                          ? 'Nothing to send'
                          : _dueCount == 1
                          ? '1 reminder to send'
                          : '$_dueCount reminders to send',
                      style: AppTextStyles.heading,
                    ),
                    if (_dueCount > 0)
                      MaskedAmount(
                        amountPaisa: _duePaisa,
                        id: PrivacyController.remindersId,
                        prefix: 'They owe ',
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
