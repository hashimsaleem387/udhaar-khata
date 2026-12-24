import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_spacing.dart';
import '../core/utils/pakistani_phone.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../widgets/confirm_dialog.dart';
import '../core/utils/save_problem.dart';

/// One form used for BOTH adding and editing a customer.
///
/// - Add:  `CustomerFormScreen()`  (empty fields)
/// - Edit: `CustomerFormScreen(customer: zahid)`  (fields filled in)
///
/// When it closes it sends back `true` if something was saved,
/// so the screen that opened it knows to reload.
class CustomerFormScreen extends StatefulWidget {
  /// The customer to edit, or null to add a new one.
  final Customer? customer;

  /// Text to start a NEW customer with, e.g. what was typed in Quick
  /// add's search ("Add 'Asif' as new customer").
  final String initialName;
  final String initialPhone;

  /// When true, a new customer is sent back (instead of `true`), so
  /// Quick add can go straight on to the amount.
  final bool returnNewCustomer;

  const CustomerFormScreen({
    super.key,
    this.customer,
    this.initialName = '',
    this.initialPhone = '',
    this.returnNewCustomer = false,
  });

  @override
  State<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends State<CustomerFormScreen> {
  /// Lets us ask the whole form "are all fields valid?".
  final _formKey = GlobalKey<FormState>();

  /// Controllers hold the text typed in each field.
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;

  /// True while saving, so the Save button can't be pressed twice.
  bool _saving = false;

  /// Short helper: are we editing (true) or adding (false)?
  bool get _isEditing => widget.customer != null;

  @override
  void initState() {
    super.initState();
    // When editing, start with the customer's current name and phone.
    // The phone is saved as "+923001234567" but shown as "0300-1234567".
    final String? phone = widget.customer?.phone;
    _nameController = TextEditingController(
      text: widget.customer?.name ?? widget.initialName,
    );
    _phoneController = TextEditingController(
      text: phone == null ? widget.initialPhone : PakistaniPhone.display(phone),
    );
  }

  @override
  void dispose() {
    // Controllers must be thrown away when the screen closes.
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  // ---- Field checks (validators) ----
  // A validator returns an error message to show under the field,
  // or null when the value is OK.

  String? _validateName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter a name';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    // Phone is optional: empty is fine.
    if (value == null || value.trim().isEmpty) return null;
    if (!PakistaniPhone.isValid(value)) {
      return 'Enter a mobile number like 0300-1234567';
    }
    return null;
  }

  /// Runs when Save is pressed.
  Future<void> _save() async {
    // Already saving (e.g. "done" pressed twice)? Do nothing.
    if (_saving) return;

    // 1. Check every field. If any is wrong, the errors appear and we stop.
    if (!_formKey.currentState!.validate()) return;

    final String name = _nameController.text.trim();
    final String phoneText = _phoneController.text.trim();
    // Empty phone is saved as null; otherwise as "+923001234567".
    final String? phone = phoneText.isEmpty
        ? null
        : PakistaniPhone.normalize(phoneText);

    setState(() => _saving = true);
    try {
      await _checkNameAndSave(name, phone);
    } catch (error, stack) {
      // Something went wrong with the database: tell the user and let
      // them press Save again, instead of freezing the button.
      logError('Could not save customer', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  /// Steps 2 to 5 of saving (split out so `_save` can catch errors).
  Future<void> _checkNameAndSave(String name, String? phone) async {
    final CustomerRepository repo = CustomerRepository.instance;
    final int? myId = widget.customer?.id;

    // 2. Same name already saved? Ask before saving a second one.
    final bool nameTaken = await repo.nameExists(name, exceptId: myId);
    // After every `await`, check the screen is still open before using
    // `context` (the user might have pressed Back meanwhile).
    if (!mounted) return;
    if (nameTaken &&
        !await _askSaveAnyway(
          title: 'Name already exists',
          message:
              'A customer named "$name" already exists. '
              'Save another customer with the same name?',
        )) {
      return;
    }

    // 3. Same phone already saved? It is probably the same person.
    if (phone != null) {
      final Customer? owner = await repo.findByPhone(phone, exceptId: myId);
      if (!mounted) return;
      if (owner != null &&
          !await _askSaveAnyway(
            title: 'Phone number already used',
            message:
                '${PakistaniPhone.display(phone)} is already saved for '
                '"${owner.name}". It may be the same person. Save anyway?',
          )) {
        return;
      }
    }

    // 4. Save: update when editing, insert when adding.
    final Customer? old = widget.customer;
    if (old != null) {
      // copyWith keeps everything else (limit, due days, tags...).
      await repo.updateCustomer(old.copyWith(name: name, phone: () => phone));
    } else {
      final int id = await repo.insertCustomer(
        Customer(name: name, phone: phone, createdAt: DateTime.now()),
      );
      if (widget.returnNewCustomer) {
        // Send the saved customer back (with its new id).
        final Customer? saved = await repo.getCustomer(id);
        if (!mounted) return;
        Navigator.pop(context, saved);
        return;
      }
    }
    if (!mounted) return;

    // 5. Show a short message and go back, saying "something was saved".
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isEditing ? 'Customer updated' : 'Customer added'),
      ),
    );
    Navigator.pop(context, true);
  }

  /// Shows a "Save anyway?" question. Returns true to go on saving.
  /// If the answer is no, the Save button works again.
  Future<bool> _askSaveAnyway({
    required String title,
    required String message,
  }) async {
    final bool saveAnyway = await showConfirmDialog(
      context,
      title: title,
      message: message,
      confirmText: 'Save anyway',
    );
    if (!saveAnyway && mounted) setState(() => _saving = false);
    return saveAnyway && mounted;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit customer' : 'Add customer'),
      ),
      body: Form(
        key: _formKey,
        // ListView so the form can scroll when the keyboard is open.
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Name *'),
              // Starts each word with a capital: "zahid khan" -> "Zahid Khan".
              textCapitalization: TextCapitalization.words,
              // The "next" key on the keyboard jumps to the phone field.
              textInputAction: TextInputAction.next,
              // Open the keyboard straight away when adding.
              autofocus: !_isEditing,
              validator: _validateName,
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _phoneController,
              decoration: const InputDecoration(
                labelText: 'Phone (optional)',
                hintText: '0300-1234567',
              ),
              // Shows the number keyboard.
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              // Pressing "done" on the keyboard also saves.
              onFieldSubmitted: (_) => _save(),
              validator: _validatePhone,
            ),
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              // `null` disables the button while saving.
              onPressed: _saving ? null : _save,
              child: Text(_isEditing ? 'Save changes' : 'Add customer'),
            ),
          ],
        ),
      ),
    );
  }
}
