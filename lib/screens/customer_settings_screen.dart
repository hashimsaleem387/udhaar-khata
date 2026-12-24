import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import 'package:flutter/services.dart';

import '../core/utils/rupee_input.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../models/message_language.dart';
import '../models/reminder_channel.dart';
import '../services/settings_controller.dart';
import '../core/utils/save_problem.dart';

/// Udhaar rules for ONE customer:
/// - days to pay (empty = the shop's default)
/// - a fixed day of the month (for salaried customers)
/// - a credit limit (empty = no limit)
/// - reminders on/off, the language of their messages, WhatsApp or SMS
///
/// Due dates are worked out when udhaar is given, so new days apply to
/// NEW udhaar; old udhaar keeps its due date.
/// When it closes it sends back `true` if something was saved.
class CustomerSettingsScreen extends StatefulWidget {
  final Customer customer;

  const CustomerSettingsScreen({super.key, required this.customer});

  @override
  State<CustomerSettingsScreen> createState() => _CustomerSettingsScreenState();
}

class _CustomerSettingsScreenState extends State<CustomerSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _dueDays;
  late final TextEditingController _monthlyDay;
  late final TextEditingController _limit;
  late bool _remindersOn;
  late MessageLanguage _language;
  late ReminderChannel _channel;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final Customer c = widget.customer;
    // Start with what is saved now; empty boxes mean "not set".
    _dueDays = TextEditingController(text: c.defaultDueDays?.toString());
    _monthlyDay = TextEditingController(text: c.fixedMonthlyDueDay?.toString());
    final int? limit = c.creditLimitPaisa;
    _limit = TextEditingController(
      text: limit == null ? null : (limit ~/ paisaPerRupee).toString(),
    );
    _remindersOn = c.remindersEnabled;
    _language = c.messageLanguage;
    _channel = c.preferredChannel;
  }

  @override
  void dispose() {
    _dueDays.dispose();
    _monthlyDay.dispose();
    _limit.dispose();
    super.dispose();
  }

  /// Empty box -> null, otherwise the number.
  int? _numberOrNull(TextEditingController box) {
    final String text = box.text.trim();
    return text.isEmpty ? null : int.parse(text);
  }

  /// A checker for "empty, or a whole number from min to max".
  String? Function(String?) _between(int min, int max) {
    return (value) {
      final String text = value?.trim() ?? '';
      if (text.isEmpty) return null;
      final int? n = int.tryParse(text);
      if (n == null || n < min || n > max) {
        return 'Enter a number from $min to $max, or leave it empty';
      }
      return null;
    };
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final int? limitRupees = _numberOrNull(_limit);
    final Customer updated = widget.customer.copyWith(
      defaultDueDays: () => _numberOrNull(_dueDays),
      fixedMonthlyDueDay: () => _numberOrNull(_monthlyDay),
      creditLimitPaisa: () =>
          limitRupees == null ? null : rupeesToPaisa(limitRupees),
      remindersEnabled: _remindersOn,
      messageLanguage: _language,
      preferredChannel: _channel,
    );
    try {
      await CustomerRepository.instance.updateCustomer(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Settings saved')));
      Navigator.pop(context, true);
    } catch (error, stack) {
      logError('Could not save customer settings', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final int shopDays =
        SettingsController.instance.settings.globalDefaultDueDays;
    final List<TextInputFormatter> digits = [
      FilteringTextInputFormatter.digitsOnly,
    ];

    return Scaffold(
      appBar: AppBar(title: Text('${widget.customer.name}: settings')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            TextFormField(
              controller: _dueDays,
              decoration: InputDecoration(
                labelText: 'Days to pay',
                hintText: 'Empty = shop default ($shopDays days)',
                suffixText: 'days',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [...digits, LengthLimitingTextInputFormatter(3)],
              validator: _between(1, 365),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _monthlyDay,
              decoration: const InputDecoration(
                labelText: 'Pays on this day every month (optional)',
                hintText: 'e.g. 10 for salaried customers',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [...digits, LengthLimitingTextInputFormatter(2)],
              validator: _between(1, 31),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Changes apply to new udhaar. A monthly day is used instead of '
              'days to pay.',
              style: AppTextStyles.small,
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _limit,
              decoration: const InputDecoration(
                labelText: 'Credit limit (optional)',
                hintText: 'Empty = no limit',
                prefixText: 'Rs ',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: const [RupeeInputFormatter()],
              validator: (v) => rupeeProblem(v) ?? _between(1, 999999999)(v),
            ),
            const SizedBox(height: AppSpacing.md),
            SwitchListTile(
              title: const Text('Reminders'),
              subtitle: const Text('Off = never remind this customer'),
              value: _remindersOn,
              onChanged: (on) => setState(() => _remindersOn = on),
              contentPadding: EdgeInsets.zero,
            ),
            DropdownButtonFormField<MessageLanguage>(
              // Long choices end with "…" instead of running off the screen.
              isExpanded: true,
              initialValue: _language,
              decoration: const InputDecoration(labelText: 'Message language'),
              items: [
                for (final MessageLanguage language in MessageLanguage.values)
                  DropdownMenuItem(
                    value: language,
                    child: Text(language.label),
                  ),
              ],
              onChanged: (language) {
                if (language != null) setState(() => _language = language);
              },
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<ReminderChannel>(
              // Long choices end with "…" instead of running off the screen.
              isExpanded: true,
              initialValue: _channel,
              decoration: const InputDecoration(labelText: 'Send reminders by'),
              items: [
                for (final ReminderChannel channel in ReminderChannel.values)
                  DropdownMenuItem(value: channel, child: Text(channel.label)),
              ],
              onChanged: (channel) {
                if (channel != null) setState(() => _channel = channel);
              },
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
