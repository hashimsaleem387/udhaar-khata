import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/customer.dart';
import '../models/customer_transaction.dart';
import '../services/database_service.dart';

/// Form to record one "Udhaar given" or "Payment received".
///
/// The same screen is used for both: `type` decides the title,
/// the colour and what gets saved.
/// When it closes it sends back `true` if an entry was saved.
class TransactionFormScreen extends StatefulWidget {
  /// Whose khata this entry goes into.
  final Customer customer;

  /// Udhaar given (gave) or payment received (got).
  final TransactionType type;

  const TransactionFormScreen({
    super.key,
    required this.customer,
    required this.type,
  });

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  /// The chosen date. Starts as today.
  DateTime _date = today();

  /// True while saving, so the button can't be pressed twice.
  bool _saving = false;

  /// Red for udhaar given, green for payment received.
  Color get _color =>
      widget.type == TransactionType.gave ? AppColors.gave : AppColors.got;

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

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    final int amount = int.parse(_amountController.text.trim());
    final String note = _noteController.text.trim();

    setState(() => _saving = true);
    try {
      await DatabaseService.instance.insertTransaction(
        CustomerTransaction(
          customerId: widget.customer.id!,
          type: widget.type,
          amount: amount,
          date: _date,
          // An empty note is saved as "no note" (null).
          note: note.isEmpty ? null : note,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${widget.type.label}: ${formatRupees(amount)} saved'),
        ),
      );
      Navigator.pop(context, true);
    } catch (error) {
      debugPrint('Could not save transaction: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.type.label),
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
              autofocus: true,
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

            ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(backgroundColor: _color),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
