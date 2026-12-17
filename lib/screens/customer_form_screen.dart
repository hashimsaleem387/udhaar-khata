import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/customer.dart';
import '../services/database_service.dart';
import '../widgets/confirm_dialog.dart';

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

  const CustomerFormScreen({super.key, this.customer});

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
    _nameController = TextEditingController(text: widget.customer?.name);
    _phoneController = TextEditingController(text: widget.customer?.phone);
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
    if (PakistaniPhone.normalize(value) == null) {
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
    // Empty phone is saved as null; otherwise in "0300-1234567" format.
    final String? phone = phoneText.isEmpty
        ? null
        : PakistaniPhone.normalize(phoneText);

    setState(() => _saving = true);
    try {
      await _checkNameAndSave(name, phone);
    } catch (error) {
      // Something went wrong with the database: tell the user and let
      // them press Save again, instead of freezing the button.
      debugPrint('Could not save customer: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  /// Steps 2 to 4 of saving (split out so `_save` can catch errors).
  Future<void> _checkNameAndSave(String name, String? phone) async {
    final DatabaseService db = DatabaseService.instance;

    // 2. Same name already saved? Ask before saving a second one.
    final bool exists = await db.customerNameExists(
      name,
      exceptId: widget.customer?.id,
    );
    // After every `await`, check the screen is still open before using
    // `context` (the user might have pressed Back meanwhile).
    if (!mounted) return;
    if (exists) {
      final bool saveAnyway = await showConfirmDialog(
        context,
        title: 'Name already exists',
        message:
            'A customer named "$name" already exists. '
            'Save another customer with the same name?',
        confirmText: 'Save anyway',
      );
      if (!mounted) return;
      if (!saveAnyway) {
        setState(() => _saving = false);
        return;
      }
    }

    // 3. Save: update when editing, insert when adding.
    final Customer? old = widget.customer;
    if (old != null) {
      await db.updateCustomer(
        Customer(
          id: old.id,
          name: name,
          phone: phone,
          createdAt: old.createdAt,
        ),
      );
    } else {
      await db.insertCustomer(
        Customer(name: name, phone: phone, createdAt: DateTime.now()),
      );
    }
    if (!mounted) return;

    // 4. Show a short message and go back, saying "something was saved".
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isEditing ? 'Customer updated' : 'Customer added'),
      ),
    );
    Navigator.pop(context, true);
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
