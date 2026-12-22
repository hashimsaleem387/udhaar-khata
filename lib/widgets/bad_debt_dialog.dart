import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../services/bad_debt.dart';

/// What the person chose in the bad-debt dialog.
class BadDebtChoice {
  final int amountPaisa;
  final String reason;

  const BadDebtChoice(this.amountPaisa, this.reason);
}

/// "Settle as bad debt": the whole balance or part of it, and why.
/// Returns null on Cancel.
Future<BadDebtChoice?> showBadDebtDialog(
  BuildContext context, {
  required String customerName,
  required int balancePaisa,
}) {
  return showDialog<BadDebtChoice>(
    context: context,
    builder: (context) =>
        _BadDebtDialog(customerName: customerName, balancePaisa: balancePaisa),
  );
}

class _BadDebtDialog extends StatefulWidget {
  final String customerName;
  final int balancePaisa;

  const _BadDebtDialog({
    required this.customerName,
    required this.balancePaisa,
  });

  @override
  State<_BadDebtDialog> createState() => _BadDebtDialogState();
}

class _BadDebtDialogState extends State<_BadDebtDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _whole = true;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_formKey.currentState!.validate()) return;
    final int paisa = _whole
        ? widget.balancePaisa
        : rupeesToPaisa(int.parse(_amount.text.trim()));
    Navigator.pop(context, BadDebtChoice(paisa, _reason.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Settle as bad debt?'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Use this only for money you no longer expect from '
                '${widget.customerName}. The udhaar stays in the khata as '
                'proof; Analytics counts it as a loss.',
                style: AppTextStyles.small,
              ),
              RadioGroup<bool>(
                groupValue: _whole,
                onChanged: (v) => setState(() => _whole = v ?? true),
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text(
                        'Whole balance (${formatMoney(widget.balancePaisa)})',
                      ),
                    ),
                    const RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: Text('Only part of it'),
                    ),
                  ],
                ),
              ),
              if (!_whole)
                TextFormField(
                  controller: _amount,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Amount',
                    prefixText: 'Rs ',
                  ),
                  validator: (v) =>
                      validateWriteOffRupees(v ?? '', widget.balancePaisa),
                ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _reason,
                decoration: const InputDecoration(
                  labelText: 'Why? (e.g. moved away)',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Please write a short reason'
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.gave,
            foregroundColor: AppColors.onMoney,
          ),
          onPressed: _confirm,
          child: const Text('Write off'),
        ),
      ],
    );
  }
}
