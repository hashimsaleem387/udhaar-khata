import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../data/customer_repository.dart';
import '../data/ledger_repository.dart';
import '../data/promise_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../models/promise_draft.dart';
import '../models/scores.dart';
import '../services/analytics_loader.dart';
import '../services/credit_warning.dart';
import '../services/receipt.dart';
import '../services/reminder_sender.dart';
import '../services/settings_controller.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/promise_picker.dart';
import '../widgets/reason_dialog.dart';
import '../widgets/reminder_permissions.dart';

/// Form to record one "Udhaar given" or "Payment received", or to
/// change one that was saved before.
///
/// The same screen is used for both types: `type` decides the title,
/// the colour and what gets saved. Pass `entry` to edit it: saving then
/// asks for a reason, which goes in the activity log.
/// When it closes it sends back `true` if something was saved.
class EntryFormScreen extends StatefulWidget {
  /// Whose khata this entry goes into.
  final Customer customer;

  /// Udhaar given or payment received.
  final EntryType type;

  /// The entry to edit, or null to add a new one.
  final LedgerEntry? entry;

  /// An amount to start with, e.g. the promised amount when you tap
  /// "Mark paid" on a reminder notification.
  final int? initialAmountPaisa;

  const EntryFormScreen({
    super.key,
    required this.customer,
    required this.type,
    this.entry,
    this.initialAmountPaisa,
  });

  @override
  State<EntryFormScreen> createState() => _EntryFormScreenState();
}

class _EntryFormScreenState extends State<EntryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  /// The chosen day. Starts as today (or the entry's day when editing).
  DateTime _date = today();

  /// Short helper: are we editing (true) or adding (false)?
  bool get _isEditing => widget.entry != null;

  /// "Customer kab dega?": only for NEW udhaar.
  late PromiseDraft _promise;
  bool get _canPromise => widget.type == EntryType.creditGiven && !_isEditing;

  @override
  void initState() {
    super.initState();
    // "Remind customer" starts on when there is a phone to send to.
    _promise = PromiseDraft(remindCustomer: widget.customer.phone != null);
    final int? start = widget.initialAmountPaisa;
    if (start != null && start > 0) {
      _amountController.text = (start ~/ paisaPerRupee).toString();
    }
    final LedgerEntry? old = widget.entry;
    if (old != null) {
      // Start with the saved values. The box shows whole rupees.
      _amountController.text = (old.amountPaisa ~/ paisaPerRupee).toString();
      _noteController.text = old.note ?? '';
      _date = dateOnly(old.createdAt);
    }
  }

  /// True while saving, so the button can't be pressed twice.
  bool _saving = false;

  /// Red for udhaar given, green for payment received.
  Color get _color =>
      widget.type == EntryType.creditGiven ? AppColors.gave : AppColors.got;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// Error message for the amount field, or null when it is OK.
  String? _validateAmount(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter an amount';
    }
    final int? amount = int.tryParse(value.trim());
    if (amount == null || amount <= 0) {
      return 'Amount must be more than 0';
    }
    return null;
  }

  /// Opens the calendar. Future dates can't be picked.
  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: today(),
    );
    // `picked` is null if the user pressed Cancel.
    if (picked != null) setState(() => _date = picked);
  }

  /// The exact time to save: now if the day is today; otherwise midday
  /// of the chosen day (we don't know the real time of an old entry).
  DateTime get _createdAt {
    // Editing and the day did not change: keep the exact old time.
    final LedgerEntry? old = widget.entry;
    if (old != null && dateOnly(old.createdAt) == _date) return old.createdAt;
    if (_date == today()) return DateTime.now();
    return DateTime(_date.year, _date.month, _date.day, 12);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    // The box takes whole rupees; the database keeps paisa.
    final int amountPaisa = rupeesToPaisa(
      int.parse(_amountController.text.trim()),
    );
    final String note = _noteController.text.trim();

    // New udhaar for a risky customer: warn first (never block).
    if (_canPromise && !await _confirmCreditWarning(amountPaisa)) return;
    if (!mounted) return;
    // A promise with reminders: make sure notifications can show.
    if (_canPromise && _promise.wantsReminders) {
      await ensureReminderPermissions(context);
      if (!mounted) return;
    }

    // Editing: ask why first. Cancel = don't save.
    String? reason;
    if (_isEditing) {
      reason = await showReasonDialog(
        context,
        title: 'Save changes?',
        message: 'Why are you changing this entry?',
        confirmText: 'Save',
        required: true,
      );
      if (reason == null) return;
    }

    setState(() => _saving = true);
    try {
      final LedgerEntry? old = widget.entry;
      if (old == null) {
        await LedgerRepository.instance.addEntry(
          LedgerEntry(
            customerId: widget.customer.id!,
            type: widget.type,
            amountPaisa: amountPaisa,
            createdAt: _createdAt,
            // An empty note is saved as "no note" (null).
            note: note.isEmpty ? null : note,
          ),
          // The promise is for the amount given now.
          promise: _canPromise && _promise.hasPromise
              ? _promise.toPromise(
                  customerId: widget.customer.id!,
                  amountPaisa: amountPaisa,
                  now: DateTime.now(),
                )
              : null,
        );
      } else {
        final bool dayChanged = dateOnly(old.createdAt) != _date;
        await LedgerRepository.instance.editEntry(
          old.copyWith(
            // Same rupees as before? Keep the exact old amount.
            amountPaisa:
                old.amountPaisa ~/ paisaPerRupee == amountPaisa ~/ paisaPerRupee
                ? old.amountPaisa
                : amountPaisa,
            createdAt: _createdAt,
            note: () => note.isEmpty ? null : note,
            // A new day = work out the due date again.
            dueDate: dayChanged ? () => null : null,
          ),
          reason: reason!,
        );
      }
      if (old == null) await _sendReceipt(amountPaisa);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEditing
                ? 'Entry updated'
                : '${widget.type.label}: ${formatMoney(amountPaisa)} saved',
          ),
        ),
      );
      Navigator.pop(context, true);
    } catch (error) {
      debugPrint('Could not save entry: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  /// When "Send a receipt after every entry" is on: opens WhatsApp/SMS
  /// with "Rs 1,200 udhaar add hua · New balance Rs 5,600", so the
  /// customer has proof. The entry is already saved, so a problem here
  /// is only logged.
  Future<void> _sendReceipt(int amountPaisa) async {
    final AppSettings settings = SettingsController.instance.settings;
    final String? phone = widget.customer.phone;
    if (!settings.shareReceiptAfterEntry || phone == null) return;
    try {
      final Customer? fresh = await CustomerRepository.instance.getCustomer(
        widget.customer.id!,
      );
      if (fresh == null) return;
      await ReminderSender.forChannel(fresh.preferredChannel).send(
        phone: phone,
        message: receiptMessage(
          type: widget.type,
          amountPaisa: amountPaisa,
          newBalancePaisa: fresh.balancePaisa,
          shopName: settings.shopName,
        ),
      );
    } catch (error) {
      debugPrint('Could not send the receipt: $error');
    }
  }

  /// Shows the credit warning (broken promises, over the limit, trust
  /// tier D or E) if there
  /// is one. True = go ahead and save.
  Future<bool> _confirmCreditWarning(int amountPaisa) async {
    final int broken = await PromiseRepository.instance.countBroken(
      widget.customer.id!,
    );
    // The trust score is extra: if it can't be worked out, it is left out.
    final TrustScore? trust = (await loadTrustScores())[widget.customer.id];
    final String? warning = creditWarningFor(
      widget.customer,
      newAmountPaisa: amountPaisa,
      brokenPromises: broken,
      now: DateTime.now(),
      trust: trust,
    );
    if (warning == null) return true;
    if (!mounted) return false;
    return showConfirmDialog(
      context,
      title: 'Udhaar dene se pehle',
      message: warning,
      confirmText: 'Save anyway',
      isDanger: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? 'Edit ${widget.type.label.toLowerCase()}'
              : widget.type.label,
        ),
        // The app bar takes the type's colour, so it's obvious which
        // kind of entry you are adding.
        backgroundColor: _color,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text(widget.customer.name, style: AppTextStyles.heading),
            const SizedBox(height: AppSpacing.md),

            // Amount: numbers only.
            TextFormField(
              controller: _amountController,
              decoration: const InputDecoration(
                labelText: 'Amount *',
                prefixText: 'Rs ',
              ),
              keyboardType: TextInputType.number,
              // Blocks anything that isn't a digit (no dots, no minus),
              // and at most 9 digits (up to Rs 999,999,999).
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(9),
              ],
              autofocus: !_isEditing,
              style: AppTextStyles.amountLarge.copyWith(color: _color),
              validator: _validateAmount,
            ),
            const SizedBox(height: AppSpacing.md),

            // Date: tap to open the calendar.
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today),
              label: Text('Date: ${formatDate(_date)}'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                alignment: Alignment.centerLeft,
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            // Optional note.
            TextFormField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. Atta 10kg, sugar',
              ),
              textCapitalization: TextCapitalization.sentences,
              maxLength: 100,
            ),
            const SizedBox(height: AppSpacing.md),

            if (_canPromise) ...[
              PromisePicker(
                value: _promise,
                customerHasPhone: widget.customer.phone != null,
                onChanged: (draft) => setState(() => _promise = draft),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(backgroundColor: _color),
              child: Text(_isEditing ? 'Save changes' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
