import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';
import '../services/database_service.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/customer_avatar.dart';
import 'customer_form_screen.dart';

/// Shows one customer: avatar, name, phone and how much they owe.
/// The app bar has Edit and Delete buttons.
///
/// It is a StatefulWidget because after editing, the screen shows the
/// new name and phone without going back first.
class CustomerDetailScreen extends StatefulWidget {
  // F: data for this customer
  final Customer customer;

  // R: must receive the customer to show
  const CustomerDetailScreen({super.key, required this.customer});

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  /// The customer as shown right now (changes after an edit).
  late Customer _customer;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
  }

  /// Opens the form filled in with this customer, then reloads.
  Future<void> _edit() async {
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerFormScreen(customer: _customer),
      ),
    );
    if (saved != true) return; // Back was pressed: nothing changed.

    // Read the fresh copy from the database (it also has the balance).
    final Customer? fresh = await DatabaseService.instance.getCustomer(
      _customer.id!,
    );
    if (!mounted || fresh == null) return;
    setState(() => _customer = fresh);
  }

  /// Asks first, then deletes the customer and all their records.
  Future<void> _delete() async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete customer?',
      message:
          'Delete ${_customer.name} and all their records? '
          'This cannot be undone.',
      confirmText: 'Delete',
      isDanger: true,
    );
    if (!confirmed) return;

    await DatabaseService.instance.deleteCustomer(_customer.id!);
    if (!mounted) return;

    // The SnackBar belongs to the whole app, so it stays visible on the
    // home screen after we go back.
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Customer deleted')));
    Navigator.pop(context);
  }

  // B: what the screen shows
  @override
  Widget build(BuildContext context) {
    final String? phone = _customer.phone;

    return Scaffold(
      appBar: AppBar(
        title: Text(_customer.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit',
            onPressed: _edit,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete',
            onPressed: _delete,
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CustomerAvatar(customer: _customer, radius: 40),
              const SizedBox(height: AppSpacing.md),
              Text(
                _customer.name,
                style: AppTextStyles.title,
                textAlign: TextAlign.center,
              ),
              // `if` inside a list: these two widgets are only added
              // when the customer has a phone number.
              if (phone != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(phone, style: AppTextStyles.small),
              ],
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Rs ${_customer.balance}',
                // Green when settled, red when they owe money.
                style: AppTextStyles.amountLarge.copyWith(
                  color: _customer.isSettled ? AppColors.got : AppColors.gave,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
