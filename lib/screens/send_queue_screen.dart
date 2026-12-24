import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_item.dart';
import '../services/privacy_controller.dart';
import '../services/send_queue_controller.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/customer_avatar.dart';
import '../widgets/empty_state.dart';
import '../widgets/masked_amount.dart';
import '../core/utils/save_problem.dart';
import '../core/utils/safe_log.dart';

/// Sends reminders one person at a time ("send queue" mode).
///
/// Tap the big button: WhatsApp (or SMS) opens with the message ready.
/// Press Send there and come back: this screen notices, marks that person
/// as sent and shows the next one. Skip moves on; Pause (or Back) stops
/// for now, and the rest can be sent later.
class SendQueueScreen extends StatefulWidget {
  final String title;
  final List<ReminderItem> items;

  /// Already sent before (a paused bulk run being resumed).
  final int alreadySent;

  /// Everyone in the run, for "7 / 23 sent".
  final int? total;

  const SendQueueScreen({
    super.key,
    required this.title,
    required this.items,
    this.alreadySent = 0,
    this.total,
  });

  @override
  State<SendQueueScreen> createState() => _SendQueueScreenState();
}

class _SendQueueScreenState extends State<SendQueueScreen> {
  late final SendQueueController _queue;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _queue = SendQueueController(
      widget.items,
      alreadySent: widget.alreadySent,
      total: widget.total,
    );
    // Coming back from WhatsApp/SMS = that person was sent.
    _lifecycle = AppLifecycleListener(onResume: () => _do(_queue.onReturned));
  }

  /// If noting "sent" or "skipped" fails, say so; the same person stays
  /// on the screen.
  Future<void> _do(Future<void> Function() step) async {
    if (!mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await step();
    } catch (error, stack) {
      logError('Send queue', error, stack);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            saveProblem(
              error,
              'Could not note this. If you already sent it, tap Skip.',
            ),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _queue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: const [PrivacyEyeButton()],
      ),
      body: ListenableBuilder(
        listenable: _queue,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: _queue.progress, minHeight: 6),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                _queue.progressLabel,
                style: AppTextStyles.heading,
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(child: _buildCurrent()),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrent() {
    final ReminderItem? item = _queue.current;
    if (item == null) {
      return EmptyState(
        icon: Icons.check_circle_outline,
        title: 'All done',
        message:
            'Sent: ${_queue.sentCount} · Skipped: ${_queue.skippedCount}'
            '${_queue.failedCount > 0 ? ' · Could not open: ${_queue.failedCount}' : ''}',
      );
    }
    final String channel = item.reminder.channel.label;
    final ReminderItem? next = _queue.next;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Row(
          children: [
            CustomerAvatar(customer: item.customer, radius: 24),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.customer.name, style: AppTextStyles.heading),
                  MaskedAmount(
                    amountPaisa: item.customer.balancePaisa,
                    id: PrivacyController.remindersId,
                    prefix: 'Owes ',
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          child: Text(item.reminder.renderedMessage, style: AppTextStyles.body),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_queue.waitingForReturn)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              'Press Send in $channel, then come back here.',
              style: AppTextStyles.small,
              textAlign: TextAlign.center,
            ),
          ),
        ElevatedButton.icon(
          onPressed: () => _do(_queue.openCurrent),
          icon: Icon(
            item.reminder.channel == ReminderChannel.sms
                ? Icons.sms_outlined
                : Icons.chat_outlined,
          ),
          label: Text(
            _queue.waitingForReturn ? 'Open $channel again' : 'Open $channel',
          ),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _do(_queue.skip),
                child: const Text('Skip'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Pause'),
              ),
            ),
          ],
        ),
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(
              'Next: ${next.customer.name}',
              style: AppTextStyles.small,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}
