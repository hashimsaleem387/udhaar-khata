import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/utils/rupee_input.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../data/promise_repository.dart';
import '../models/customer.dart';
import '../models/payment_promise.dart';
import '../models/promise_draft.dart';
import '../services/promise_times.dart';
import '../widgets/promise_picker.dart';
import '../widgets/reminder_permissions.dart';
import '../core/utils/save_problem.dart';

/// Records a promise from the customer screen ("Kal tak de dunga"), or
/// moves an existing one to a new time (`existing`).
///
/// Moving keeps the old promise as "rescheduled" for the record, and
/// counts how often it was moved.
/// When it closes it sends back `true` if something was saved.
class PromiseFormScreen extends StatefulWidget {
  final Customer customer;

  /// The promise to move, or null for a new one.
  final PaymentPromise? existing;

  const PromiseFormScreen({super.key, required this.customer, this.existing});

  @override
  State<PromiseFormScreen> createState() => _PromiseFormScreenState();
}

class _PromiseFormScreenState extends State<PromiseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late PromiseDraft _draft;
  bool _saving = false;

  bool get _isMoving => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final PaymentPromise? old = widget.existing;
    // New promise: start with everything they owe.
    final int startPaisa = old?.amountPaisa ?? widget.customer.balancePaisa;
    _amount = TextEditingController(
      text: startPaisa > 0 ? '${startPaisa ~/ paisaPerRupee}' : '',
    );
    if (old != null) {
      final choices = preReminderChoicesOf(old.preReminderOffsets);
      _draft = PromiseDraft(
        remindMe: old.remindOwner,
        remindCustomer: old.remindCustomer,
        dayBefore: choices.dayBefore,
        morningOf: choices.morningOf,
      );
    } else {
      _draft = PromiseDraft(remindCustomer: widget.customer.phone != null);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final DateTime? at = _draft.promisedAt;
    if (at == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose when they will pay.')),
      );
      return;
    }
    setState(() => _saving = true);
    if (_draft.wantsReminders) await ensureReminderPermissions(context);

    try {
      final PromiseRepository repo = PromiseRepository.instance;
      final PaymentPromise? old = widget.existing;
      if (old != null) {
        await repo.reschedule(old, at);
      } else {
        await repo.addPromise(
          _draft.toPromise(
            customerId: widget.customer.id!,
            amountPaisa: rupeesToPaisa(int.parse(_amount.text.trim())),
            now: DateTime.now(),
          ),
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Promise saved for ${formatDateTime(at)}')),
      );
      Navigator.pop(context, true);
    } catch (error, stack) {
      logError('Could not save promise', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final PaymentPromise? old = widget.existing;
    return Scaffold(
      appBar: AppBar(title: Text(_isMoving ? 'Move promise' : 'New promise')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text(widget.customer.name, style: AppTextStyles.heading),
            if (old != null)
              Text(
                'Was promised for ${formatDateTime(old.promisedAt)}',
                style: AppTextStyles.small,
              ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _amount,
              // The amount of a moved promise stays the same.
              enabled: !_isMoving,
              decoration: const InputDecoration(
                labelText: 'Amount they will pay *',
                prefixText: 'Rs ',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [const RupeeInputFormatter()],
              validator: (value) {
                final String? paisa = rupeeProblem(value);
                if (paisa != null) return paisa;
                final int? rupees = int.tryParse(value?.trim() ?? '');
                if (rupees == null || rupees <= 0) {
                  return 'Amount must be more than 0';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.md),
            PromisePicker(
              value: _draft,
              required: true,
              customerHasPhone: widget.customer.phone != null,
              onChanged: (draft) => setState(() => _draft = draft),
            ),
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_isMoving ? 'Move promise' : 'Save promise'),
            ),
          ],
        ),
      ),
    );
  }
}
