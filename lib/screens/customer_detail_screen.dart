import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../core/utils/pakistani_phone.dart';
import '../data/customer_repository.dart';
import '../data/ledger_repository.dart';
import '../models/customer.dart';
import '../models/ledger_entry.dart';
import '../services/privacy_controller.dart';
import '../services/whatsapp_service.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/customer_avatar.dart';
import '../widgets/empty_state.dart';
import '../widgets/ledger_entry_tile.dart';
import '../widgets/masked_amount.dart';
import 'customer_form_screen.dart';
import 'entry_form_screen.dart';

/// One customer's khata:
/// - top: avatar, name, phone and balance
/// - middle: history of every udhaar and payment, newest first
/// - bottom: "Udhaar given" and "Payment received" buttons
/// - app bar: Edit and Archive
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

  /// This customer's entries, newest first (deleted ones left out).
  List<LedgerEntry> _entries = [];

  bool _loading = true;
  bool _loadFailed = false;

  /// All of this customer's amounts share one privacy id (one eye).
  String get _privacyId => PrivacyController.customerId(_customer.id!);

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _loadData();
  }

  /// Reads the customer (for the new balance) and their history again.
  Future<void> _loadData() async {
    final int id = _customer.id!;
    try {
      final Customer? fresh = await CustomerRepository.instance.getCustomer(id);
      final List<LedgerEntry> entries = await LedgerRepository.instance
          .getEntries(id);
      if (!mounted) return;
      setState(() {
        if (fresh != null) _customer = fresh;
        _entries = entries;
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

  /// Asks first, then archives the customer. Archiving hides them from
  /// the lists but KEEPS their khata, so nothing is lost.
  Future<void> _archive() async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Archive customer?',
      message:
          '${_customer.name} will be hidden from your lists. '
          'Their khata is kept, and you can bring them back later.',
      confirmText: 'Archive',
      isDanger: true,
    );
    if (!confirmed) return;

    await CustomerRepository.instance.archiveCustomer(_customer.id!);
    if (!mounted) return;

    // The SnackBar belongs to the whole app, so it stays visible on the
    // home screen after we go back.
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${_customer.name} archived')));
    Navigator.pop(context);
  }

  /// Opens the udhaar/payment form. Reloads if something was saved.
  Future<void> _addEntry(EntryType type) async {
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => EntryFormScreen(customer: _customer, type: type),
      ),
    );
    if (saved == true) await _loadData();
  }

  /// Asks first, then hides one entry (e.g. typed by mistake).
  /// An "Undo" button on the message brings it straight back.
  Future<void> _deleteEntry(LedgerEntry entry) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete entry?',
      message:
          '${entry.type.label} of ${formatMoney(entry.amountPaisa.abs())} on '
          '${formatDate(entry.createdAt)}. It will be removed from the khata '
          '(a copy stays in the activity log).',
      confirmText: 'Delete',
      isDanger: true,
    );
    if (!confirmed) return;

    final LedgerRepository repo = LedgerRepository.instance;
    await repo.deleteEntry(entry);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Entry deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await repo.restoreEntry(entry);
            await _loadData();
          },
        ),
      ),
    );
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
        balanceText: formatMoney(_customer.balancePaisa),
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
            icon: const Icon(Icons.archive_outlined),
            tooltip: 'Archive',
            onPressed: _archive,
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
                  onPressed: () => _addEntry(EntryType.creditGiven),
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
                  onPressed: () => _addEntry(EntryType.paymentReceived),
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
              if (phone != null)
                Text(PakistaniPhone.display(phone), style: AppTextStyles.small),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(balanceLabel, style: AppTextStyles.small),
            // `.abs()` removes the minus sign: an advance of -200
            // is shown as "Rs 200" with the label "Advance".
            // This eye also shows/hides every amount in the history.
            MaskedAmount(
              amountPaisa: _customer.balancePaisa.abs(),
              id: _privacyId,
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
    if (_entries.isEmpty) {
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
            'History (${_entries.length}) · long-press to delete',
            style: AppTextStyles.label,
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: _entries.length,
            // A thin line between rows (style comes from AppTheme).
            separatorBuilder: (context, index) => const Divider(),
            itemBuilder: (context, index) {
              final LedgerEntry entry = _entries[index];
              return LedgerEntryTile(
                entry: entry,
                privacyId: _privacyId,
                onLongPress: () => _deleteEntry(entry),
              );
            },
          ),
        ),
      ],
    );
  }
}
