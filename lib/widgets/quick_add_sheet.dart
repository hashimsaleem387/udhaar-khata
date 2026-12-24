import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../data/ledger_repository.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../services/privacy_controller.dart';
import '../services/quick_amount.dart';
import 'customer_picker_sheet.dart';
import 'entry_helpers.dart';
import 'masked_amount.dart';
import 'saved_check.dart';
import '../core/utils/save_problem.dart';

/// Quick add, for a busy counter: pick a customer → tap an amount →
/// Udhaar or Payment. Saved with today's date and the usual due date;
/// a snackbar offers Undo.
Future<void> showQuickAdd(BuildContext context) async {
  final Customer? customer = await showCustomerPicker(
    context,
    recentFirst: true,
    // "+ Add new customer" at the top; then straight to the amount.
    allowAddNew: true,
    title: 'Quick add: who?',
  );
  if (customer == null || !context.mounted) return;
  final _Saved? saved = await showModalBottomSheet<_Saved>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _QuickAddSheet(customer: customer),
  );
  if (saved == null || !context.mounted) return;
  showSavedCheck(
    context,
    color: saved.entry.increasesDue ? AppColors.gave : AppColors.got,
  );

  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '${customer.name}: ${saved.entry.type.label}'
        '${PrivacyController.instance.moneyIfShown(saved.entry.amountPaisa)} saved',
      ),
      // Closes by itself after a few seconds (with Undo it would
      // otherwise stay until tapped).
      persist: false,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          try {
            await LedgerRepository.instance.deleteEntry(
              saved.entry,
              reason: 'Undo after Quick add',
            );
          } catch (error, stack) {
            logError('Could not undo', error, stack);
            messenger.showSnackBar(
              const SnackBar(content: Text('Could not undo. Open the khata.')),
            );
          }
        },
      ),
    ),
  );
  await sendReceiptIfWanted(
    customer,
    saved.entry.type,
    saved.entry.amountPaisa,
  );
}

/// What the sheet saved (with its database id, for Undo).
class _Saved {
  final LedgerEntry entry;

  const _Saved(this.entry);
}

class _QuickAddSheet extends StatefulWidget {
  final Customer customer;

  const _QuickAddSheet({required this.customer});

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  /// Whole rupees as typed, e.g. "1500".
  String _amount = '';
  bool _saving = false;

  static const List<int> _chips = [100, 500, 1000];

  void _press(String key) {
    HapticFeedback.selectionClick();
    setState(() => _amount = pressAmountKey(_amount, key));
  }

  Future<void> _save(EntryType type) async {
    final int rupees = amountRupees(_amount);
    if (rupees <= 0 || _saving) return;
    final int paisa = rupeesToPaisa(rupees);
    // Block both buttons NOW, before anything is waited for: otherwise a
    // fast double tap saves the entry twice.
    setState(() => _saving = true);
    try {
      if (type == EntryType.creditGiven &&
          !await confirmCreditWarning(context, widget.customer, paisa)) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      final LedgerEntry entry = LedgerEntry(
        customerId: widget.customer.id!,
        type: type,
        amountPaisa: paisa,
        createdAt: DateTime.now(),
      );
      final int id = await LedgerRepository.instance.addEntry(entry);
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.pop(context, _Saved(entry.withId(id)));
    } catch (error, stack) {
      logError('Quick add failed', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final Customer c = widget.customer;
    final bool ready = amountRupees(_amount) > 0 && !_saving;
    // Scrolls if the phone is short or the text is very big.
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.name,
                    style: AppTextStyles.heading,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                // Flexible: may shrink so the name keeps some room.
                Flexible(
                  child: MaskedAmount(
                    amountPaisa: c.balancePaisa.abs(),
                    id: PrivacyController.customerId(c.id!),
                    prefix: c.hasAdvance ? 'Advance ' : 'Owes ',
                    style: AppTextStyles.small,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            // The amount, big and easy to read.
            Text(
              _amount.isEmpty
                  ? 'Rs 0'
                  : formatMoney(rupeesToPaisa(amountRupees(_amount))),
              textAlign: TextAlign.center,
              style: AppTextStyles.amountLarge.copyWith(fontSize: 36),
            ),
            const SizedBox(height: AppSpacing.sm),
            // Wrap: the chips go onto two lines if they do not fit.
            Wrap(
              alignment: WrapAlignment.center,
              runSpacing: 4,
              children: [
                for (final int chip in _chips)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ActionChip(
                      label: Text(formatMoney(rupeesToPaisa(chip))),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _amount = '$chip');
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _keypad(),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                _bigButton(
                  'Udhaar Diya',
                  Icons.arrow_upward,
                  AppColors.gave,
                  ready ? () => _save(EntryType.creditGiven) : null,
                ),
                const SizedBox(width: AppSpacing.md),
                _bigButton(
                  'Payment Mili',
                  Icons.arrow_downward,
                  AppColors.got,
                  ready ? () => _save(EntryType.paymentReceived) : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 1–9, then 00 · 0 · ⌫. Big keys for thumbs.
  Widget _keypad() {
    const List<List<String>> rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      [doubleZeroKey, '0', backspaceKey],
    ];
    return Column(
      children: [
        for (final List<String> row in rows)
          Row(
            children: [
              for (final String key in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: SizedBox(
                      height: 52,
                      child: OutlinedButton(
                        onPressed: () => _press(key),
                        onLongPress: key == backspaceKey
                            ? () => setState(() => _amount = '')
                            : null,
                        child: key == backspaceKey
                            ? const Icon(
                                Icons.backspace_outlined,
                                semanticLabel: 'Delete',
                              )
                            : Text(key, style: AppTextStyles.heading),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _bigButton(
    String text,
    IconData icon,
    Color color,
    VoidCallback? onPressed,
  ) {
    return Expanded(
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(text),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: AppColors.onMoney,
          minimumSize: const Size.fromHeight(56),
        ),
      ),
    );
  }
}
