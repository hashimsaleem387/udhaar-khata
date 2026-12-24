import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../data/reminder_repository.dart';
import '../data/template_repository.dart';
import '../models/customer.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_template.dart';
import '../services/reminder_delivery.dart';
import '../services/reminder_messages.dart';
import '../services/settings_controller.dart';
import '../widgets/customer_avatar.dart';
import '../widgets/customer_picker_sheet.dart';
import '../widgets/reminder_permissions.dart';
import '../core/utils/save_problem.dart';

/// One custom reminder: pick a customer, start from a template or write
/// your own words, then send it now or at a time you choose. A planned
/// one comes as a notification at that time, with a one-tap Send button.
class NewReminderScreen extends StatefulWidget {
  /// Start with this customer already chosen (from their khata screen).
  final Customer? customer;

  const NewReminderScreen({super.key, this.customer});

  @override
  State<NewReminderScreen> createState() => _NewReminderScreenState();
}

class _NewReminderScreenState extends State<NewReminderScreen> {
  final _message = TextEditingController();
  Customer? _customer;
  List<ReminderTemplate> _templates = [];
  ReminderTemplate? _template;
  ReminderChannel _channel = ReminderChannel.whatsapp;

  /// Null = send now; otherwise when to send.
  DateTime? _scheduleAt;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadTemplates();
    final Customer? c = widget.customer;
    if (c != null) _setCustomer(c);
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _loadTemplates() async {
    try {
      final List<ReminderTemplate> all = await TemplateRepository.instance
          .getTemplates();
      if (mounted) setState(() => _templates = all);
    } catch (error, stack) {
      logError('Could not load templates', error, stack);
    }
  }

  void _setCustomer(Customer c) {
    setState(() {
      _customer = c;
      _channel = c.preferredChannel;
    });
    final ReminderTemplate? t = _template;
    if (t != null) _useTemplate(t);
  }

  /// Fills the message box from a template, for the chosen customer.
  void _useTemplate(ReminderTemplate t) {
    final Customer? c = _customer;
    setState(() => _template = t);
    if (c == null) return;
    _message.text = customerMessage(
      c,
      SettingsController.instance.settings,
      t,
      DateTime.now(),
    );
  }

  Future<void> _pickCustomer() async {
    final Customer? c = await showCustomerPicker(context);
    if (c != null) _setCustomer(c);
  }

  Future<void> _pickTime() async {
    final DateTime now = DateTime.now();
    final DateTime start = _scheduleAt ?? now.add(const Duration(hours: 1));
    final DateTime? day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
    );
    if (time == null) return;
    setState(() {
      _scheduleAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _go() async {
    final Customer? c = _customer;
    final String text = _message.text.trim();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (c == null || text.isEmpty || _busy) return;
    if (c.phone == null) {
      messenger.showSnackBar(
        SnackBar(content: Text('${c.name} has no phone number.')),
      );
      return;
    }
    final DateTime? at = _scheduleAt;
    if (at != null && !at.isAfter(DateTime.now())) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Pick a time in the future.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      if (at == null) {
        final bool opened = await sendNewMessage(
          customer: c,
          message: text,
          channel: _channel,
          templateId: _template?.id,
        );
        if (!opened) {
          messenger.showSnackBar(
            SnackBar(content: Text('Could not open ${_channel.label}.')),
          );
          if (mounted) setState(() => _busy = false);
          return;
        }
      } else {
        await ensureReminderPermissions(context);
        await ReminderRepository.instance.addManual(
          Reminder(
            customerId: c.id!,
            scheduledAt: at,
            channel: _channel,
            templateId: _template?.id,
            renderedMessage: text,
            kind: ReminderKind.manual,
          ),
        );
        messenger.showSnackBar(
          SnackBar(content: Text('Reminder planned for ${formatDateTime(at)}')),
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (error, stack) {
      logError('Could not save reminder', error, stack);
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final Customer? c = _customer;
    final DateTime? at = _scheduleAt;
    return Scaffold(
      appBar: AppBar(title: const Text('New reminder')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: c == null
                ? const CircleAvatar(child: Icon(Icons.person_add_alt))
                : CustomerAvatar(customer: c),
            title: Text(c?.name ?? 'Choose a customer'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickCustomer,
          ),
          const SizedBox(height: AppSpacing.sm),
          DropdownButtonFormField<ReminderTemplate?>(
            // Long choices end with "…" instead of running off the screen.
            isExpanded: true,
            initialValue: _template,
            decoration: const InputDecoration(labelText: 'Start from'),
            items: [
              const DropdownMenuItem(value: null, child: Text('My own words')),
              for (final ReminderTemplate t in _templates)
                DropdownMenuItem(value: t, child: Text(t.name)),
            ],
            onChanged: (t) {
              if (t == null) {
                setState(() => _template = null);
              } else {
                _useTemplate(t);
              }
            },
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _message,
            decoration: const InputDecoration(
              labelText: 'Message',
              alignLabelWithHint: true,
            ),
            minLines: 4,
            maxLines: 8,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<ReminderChannel>(
            segments: [
              for (final ReminderChannel ch in ReminderChannel.values)
                ButtonSegment(value: ch, label: Text(ch.label)),
            ],
            selected: {_channel},
            onSelectionChanged: (s) => setState(() => _channel = s.first),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Send now')),
              ButtonSegment(value: true, label: Text('Later')),
            ],
            selected: {at != null},
            onSelectionChanged: (s) {
              if (s.first) {
                _pickTime();
              } else {
                setState(() => _scheduleAt = null);
              }
            },
          ),
          if (at != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(formatDateTime(at)),
              subtitle: const Text(
                'You get a notification then, with a Send button',
              ),
              onTap: _pickTime,
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'The message opens in ${_channel.label} ready to go; you press '
            'Send.',
            style: AppTextStyles.small,
          ),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton(
            onPressed: c == null || _message.text.trim().isEmpty || _busy
                ? null
                : _go,
            child: Text(at == null ? 'Open ${_channel.label}' : 'Plan it'),
          ),
        ],
      ),
    );
  }
}
