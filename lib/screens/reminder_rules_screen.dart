import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import '../widgets/time_of_day_tile.dart';
import '../core/utils/save_problem.dart';

/// Due dates and the automatic reminder rules:
/// - days to pay (shop default) and grace days
/// - remind X days before, on the due date, and every N days when overdue
/// - quiet hours, the weekly limit per customer, the daily digest time
/// - send a receipt after every entry
class ReminderRulesScreen extends StatefulWidget {
  const ReminderRulesScreen({super.key});

  @override
  State<ReminderRulesScreen> createState() => _ReminderRulesScreenState();
}

class _ReminderRulesScreenState extends State<ReminderRulesScreen> {
  final _formKey = GlobalKey<FormState>();
  late AppSettings _s;
  late final TextEditingController _dueDays;
  late final TextEditingController _grace;
  late final TextEditingController _before;
  late final TextEditingController _every;
  late final TextEditingController _perWeek;
  late final TextEditingController _quietDays;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _s = SettingsController.instance.settings;
    _dueDays = TextEditingController(text: '${_s.globalDefaultDueDays}');
    _grace = TextEditingController(text: '${_s.graceDays}');
    _before = TextEditingController(text: '${_s.remindBeforeDueDays}');
    _every = TextEditingController(text: '${_s.overdueRepeatDays}');
    _perWeek = TextEditingController(
      text: '${_s.maxRemindersPerCustomerPerWeek}',
    );
    _quietDays = TextEditingController(text: '${_s.disappearingAfterDays}');
  }

  @override
  void dispose() {
    for (final c in [_dueDays, _grace, _before, _every, _perWeek, _quietDays]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final AppSettings updated = _s.copyWith(
      globalDefaultDueDays: int.parse(_dueDays.text),
      graceDays: int.parse(_grace.text),
      remindBeforeDueDays: int.parse(_before.text),
      overdueRepeatDays: int.parse(_every.text),
      maxRemindersPerCustomerPerWeek: int.parse(_perWeek.text),
      disappearingAfterDays: int.parse(_quietDays.text),
    );
    try {
      await SettingsController.instance.update(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Reminder rules saved')));
      Navigator.pop(context);
    } catch (error, stack) {
      logError('Could not save rules', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  /// A whole-number box from `min` to `max`.
  Widget _number(
    TextEditingController controller,
    String label,
    int min,
    int max, {
    String? hint,
    String suffix = 'days',
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          helperText: hint,
          suffixText: suffix,
        ),
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        validator: (value) {
          final int? n = int.tryParse(value?.trim() ?? '');
          if (n == null || n < min || n > max) {
            return 'Enter a number from $min to $max';
          }
          return null;
        },
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm),
    child: Text(text, style: AppTextStyles.heading),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reminder rules')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            _heading('Due dates'),
            _number(
              _dueDays,
              'Days to pay (shop default)',
              1,
              365,
              hint: 'Customers can have their own in their settings',
            ),
            _number(
              _grace,
              'Grace days',
              0,
              30,
              hint: 'Extra days before udhaar counts as late',
            ),
            _heading('Automatic reminders'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Plan reminders automatically'),
              subtitle: const Text(
                'They appear in "Due today"; you still press Send',
              ),
              value: _s.autoRemindersEnabled,
              onChanged: (on) =>
                  setState(() => _s = _s.copyWith(autoRemindersEnabled: on)),
            ),
            _number(
              _before,
              'Remind before the due date',
              0,
              30,
              hint: '0 = don\'t. Friendly tone.',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Remind on the due date'),
              value: _s.remindOnDueDate,
              onChanged: (on) =>
                  setState(() => _s = _s.copyWith(remindOnDueDate: on)),
            ),
            _number(
              _every,
              'When overdue, remind every',
              1,
              30,
              hint: 'Gets firmer each time: friendly → firm → final',
            ),
            _number(
              _perWeek,
              'Most reminders per customer in a week',
              1,
              14,
              suffix: 'reminders',
            ),
            _number(
              _quietDays,
              'Customer is "disappearing" after',
              3,
              180,
              suffix: 'days',
              hint: 'Owes money and no entry for this long (Analytics)',
            ),
            TimeOfDayTile(
              title: 'Daily list at',
              subtitle: '"Aaj 8 customers ko remind karna hai"',
              minutes: _s.dailyDigestMinutes,
              onChanged: (m) =>
                  setState(() => _s = _s.copyWith(dailyDigestMinutes: m)),
            ),
            TimeOfDayTile(
              title: 'Quiet hours start',
              subtitle: 'No reminders from this time...',
              minutes: _s.quietHoursStartMinutes,
              onChanged: (m) =>
                  setState(() => _s = _s.copyWith(quietHoursStartMinutes: m)),
            ),
            TimeOfDayTile(
              title: 'Quiet hours end',
              subtitle: '...until this time',
              minutes: _s.quietHoursEndMinutes,
              onChanged: (m) =>
                  setState(() => _s = _s.copyWith(quietHoursEndMinutes: m)),
            ),
            _heading('Receipts'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Send a receipt after every entry'),
              subtitle: const Text(
                '"Rs 1,200 udhaar add hua · New balance Rs 5,600": the '
                'customer has proof, so there are no disputes',
              ),
              value: _s.shareReceiptAfterEntry,
              onChanged: (on) =>
                  setState(() => _s = _s.copyWith(shareReceiptAfterEntry: on)),
            ),
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
