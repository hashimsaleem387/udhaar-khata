import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../models/customer.dart';
import '../models/customer_transaction.dart';
import '../services/database_service.dart';
import '../services/whatsapp_service.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/customer_avatar.dart';
import '../widgets/empty_state.dart';
import '../widgets/transaction_tile.dart';
import 'customer_form_screen.dart';
import 'transaction_form_screen.dart';

/// One customer's khata:
/// - top: avatar, name, phone and balance
/// - middle: history of every udhaar and payment, newest first
/// - bottom: "Udhaar given" and "Payment received" buttons
/// - app bar: Edit and Delete
class CustomerDetailScreen extends StatefulWidget {
  // F: data for this customer
  final Customer customer;

  // R: must receive the customer to show
  const CustomerDetailScreen({super.key, required this.customer});

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  /// The customer as shown right now (changes after an edit or a new
  /// entry, because the balance changes).
  late Customer _customer;

  /// This customer's entries, newest first.
  List<CustomerTransaction> _transactions = [];

  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _loadData();
  }

  /// Reads the customer (for the new balance) and their history again.
  Future<void> _loadData() async {
    final DatabaseService db = DatabaseService.instance;
    final int id = _customer.id!;
    try {
      final Customer? fresh = await db.getCustomer(id);
      final List<CustomerTransaction> entries = await db.getTransactions(id);
      if (!mounted) return;
      setState(() {
        if (fresh != null) _customer = fresh;
        _transactions = entries;
        _loading = false;
        _loadFailed = false;
      });
    } catch (error) {
      debugPrint('Could not load customer: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Opens the form filled in with this customer, then reloads.
  Future<void> _edit() async {
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerFormScreen(customer: _customer),
      ),
    );
    if (saved == true) await _loadData();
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

  /// Opens the udhaar/payment form. Reloads if something was saved.
  Future<void> _addTransaction(TransactionType type) async {
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) =>
            TransactionFormScreen(customer: _customer, type: type),
      ),
    );
    if (saved == true) await _loadData();
  }

  /// Asks first, then deletes one entry (e.g. typed by mistake).
  Future<void> _deleteTransaction(CustomerTransaction entry) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete entry?',
      message:
          '${entry.type.label} of ${formatRupees(entry.amount)} on '
          '${formatDate(entry.date)}. This cannot be undone.',
      confirmText: 'Delete',
      isDanger: true,
    );
    if (!confirmed) return;

    await DatabaseService.instance.deleteTransaction(entry.id!);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Entry deleted')));
    await _loadData();
  }

  /// Opens WhatsApp with the reminder already typed in.
  Future<void> _sendReminder(String phone) async {
    // No udhaar = nothing to remind about.
    if (!_customer.owesMoney) {
      _showMessage('${_customer.name} has no udhaar to remind about.');
      return;
    }

    final bool opened = await WhatsAppService.openReminder(
      phone: phone,
      message: WhatsAppService.reminderMessage(
        name: _customer.name,
        balanceText: formatRupees(_customer.balance),
      ),
    );
    if (!opened) {
      _showMessage('Could not open WhatsApp. Is it installed?');
    }
  }

  /// Shows a short message at the bottom of the screen.
  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // B: what the screen shows
  @override
  Widget build(BuildContext context) {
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
      body: Column(
        children: [
          _buildHeader(),
          // History takes all the space left between header and buttons.
          Expanded(child: _buildHistory()),
        ],
      ),
      // The two buttons stay at the bottom, above the phone's nav bar.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _addTransaction(TransactionType.gave),
                  icon: const Icon(Icons.arrow_upward),
                  label: const Text('Udhaar given'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.gave,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _addTransaction(TransactionType.got),
                  icon: const Icon(Icons.arrow_downward),
                  label: const Text('Payment received'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.got,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Top part: avatar, name, phone and the balance.
  Widget _buildHeader() {
    final String? phone = _customer.phone;

    // What to say above the amount, and its colour.
    final String balanceLabel;
    if (_customer.owesMoney) {
      balanceLabel = 'You will get';
    } else if (_customer.hasAdvance) {
      balanceLabel = 'Advance (you will give)';
    } else {
      balanceLabel = 'Settled';
    }
    final Color balanceColor = _customer.owesMoney
        ? AppColors.gave
        : AppColors.got;

    return Card(
      margin: const EdgeInsets.all(AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            _buildNameAndBalance(phone, balanceLabel, balanceColor),
            // The WhatsApp button is only shown when there is a phone
            // number to send to.
            if (phone != null) ...[
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: () => _sendReminder(phone),
                icon: const Icon(Icons.chat),
                label: const Text('Send WhatsApp reminder'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.got,
                  side: const BorderSide(color: AppColors.got),
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One row: avatar, name + phone, and the balance on the right.
  Widget _buildNameAndBalance(
    String? phone,
    String balanceLabel,
    Color balanceColor,
  ) {
    return Row(
      children: [
        CustomerAvatar(customer: _customer, radius: 28),
        const SizedBox(width: AppSpacing.md),
        // Name and phone take the free space in the middle.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_customer.name, style: AppTextStyles.heading),
              if (phone != null) Text(phone, style: AppTextStyles.small),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(balanceLabel, style: AppTextStyles.small),
            // `.abs()` removes the minus sign: an advance of -200
            // is shown as "Rs 200" with the label "Advance".
            Text(
              formatRupees(_customer.balance.abs()),
              style: AppTextStyles.amountLarge.copyWith(color: balanceColor),
            ),
          ],
        ),
      ],
    );
  }

  /// Middle part: spinner, message, or the list of entries.
  Widget _buildHistory() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) {
      return const EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load history',
        message: 'Go back and open this customer again.',
      );
    }
    if (_transactions.isEmpty) {
      return const EmptyState(
        icon: Icons.receipt_long,
        title: 'No entries yet',
        message: 'Use the buttons below to add udhaar or a payment.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Text(
            'History (${_transactions.length}) · long-press to delete',
            style: AppTextStyles.label,
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: _transactions.length,
            // A thin line between rows (style comes from AppTheme).
            separatorBuilder: (context, index) => const Divider(),
            itemBuilder: (context, index) {
              final CustomerTransaction entry = _transactions[index];
              return TransactionTile(
                transaction: entry,
                onLongPress: () => _deleteTransaction(entry),
              );
            },
          ),
        ),
      ],
    );
  }
}
