import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../models/promise_draft.dart';
import '../services/promise_times.dart';

/// "Customer kab dega?": quick chips (Aaj shaam, Kal, 3 din ...), or pick
/// a date and time, then the reminder switches.
///
/// The form owns the value: this widget shows `value` and reports every
/// change through `onChanged`.
class PromisePicker extends StatelessWidget {
  final PromiseDraft value;
  final ValueChanged<PromiseDraft> onChanged;

  /// Without a phone number, "Remind customer" can't be used.
  final bool customerHasPhone;

  /// True on the promise screen, where a date is required: no "remove".
  final bool required;

  const PromisePicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.customerHasPhone,
    this.required = false,
  });

  /// Opens the calendar, then the clock. Only future times are allowed.
  Future<void> _pickDateAndTime(BuildContext context) async {
    final DateTime now = DateTime.now();
    final DateTime start = value.promisedAt ?? now.add(const Duration(days: 1));
    final DateTime? day = await showDatePicker(
      context: context,
      initialDate: start.isBefore(now) ? now : start,
      firstDate: dateOnly(now),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Customer kab dega?',
    );
    if (day == null || !context.mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        value.promisedAt ?? DateTime(day.year, day.month, day.day, promiseHour),
      ),
    );
    if (time == null || !context.mounted) return;
    final DateTime picked = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    if (!picked.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please pick a time in the future.')),
      );
      return;
    }
    onChanged(value.copyWith(promisedAt: () => picked, choice: () => null));
  }

  @override
  Widget build(BuildContext context) {
    final DateTime now = DateTime.now();
    final DateTime? promisedAt = value.promisedAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          required ? 'Customer kab dega?' : 'Customer kab dega? (optional)',
          style: AppTextStyles.bodyBold,
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final PromiseChoice choice in PromiseChoice.values)
              if (promiseTimeFor(choice, now) case final DateTime time)
                ChoiceChip(
                  label: Text(choice.label),
                  selected: value.choice == choice,
                  onSelected: (selected) => onChanged(
                    selected
                        ? value.copyWith(
                            promisedAt: () => time,
                            choice: () => choice,
                          )
                        : value.copyWith(
                            promisedAt: () => null,
                            choice: () => null,
                          ),
                  ),
                ),
            ActionChip(
              avatar: const Icon(Icons.event, size: 18),
              label: const Text('Pick date & time'),
              onPressed: () => _pickDateAndTime(context),
            ),
          ],
        ),
        if (promisedAt != null) ..._buildChosen(promisedAt),
      ],
    );
  }

  /// The chosen time and the reminder switches.
  List<Widget> _buildChosen(DateTime promisedAt) {
    return [
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          const Icon(Icons.handshake_outlined, color: AppColors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Promise: ${formatDateTime(promisedAt)}',
              style: AppTextStyles.bodyBold.copyWith(color: AppColors.primary),
            ),
          ),
          if (!required)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'No promise',
              onPressed: () => onChanged(
                value.copyWith(promisedAt: () => null, choice: () => null),
              ),
            ),
        ],
      ),
      SwitchListTile(
        title: const Text('Remind me'),
        subtitle: const Text('A notification on this phone at that time'),
        value: value.remindMe,
        onChanged: (on) => onChanged(value.copyWith(remindMe: on)),
        contentPadding: EdgeInsets.zero,
      ),
      SwitchListTile(
        title: const Text('Remind customer'),
        subtitle: Text(
          customerHasPhone
              ? 'Adds "Send WhatsApp" and "Send SMS" to the notification'
              : 'Save a phone number first',
        ),
        value: customerHasPhone && value.remindCustomer,
        onChanged: customerHasPhone
            ? (on) => onChanged(value.copyWith(remindCustomer: on))
            : null,
        contentPadding: EdgeInsets.zero,
      ),
      if (value.remindMe || value.remindCustomer) ...[
        CheckboxListTile(
          title: const Text('Also 1 day before'),
          value: value.dayBefore,
          onChanged: (on) => onChanged(value.copyWith(dayBefore: on ?? false)),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
        ),
        if (promisedAt.hour > morningReminderHour)
          CheckboxListTile(
            title: const Text('Also on the morning of the day (9 AM)'),
            value: value.morningOf,
            onChanged: (on) =>
                onChanged(value.copyWith(morningOf: on ?? false)),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
          ),
        // Be honest about how "remind customer" works.
        Text(
          'The customer does not have this app. At the time, YOU get a '
          'notification; "Send WhatsApp" or "Send SMS" opens it with the '
          'message written, and you press Send.',
          style: AppTextStyles.small,
        ),
      ],
    ];
  }
}
