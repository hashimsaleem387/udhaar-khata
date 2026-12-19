import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/customer_search.dart';
import '../data/customer_repository.dart';
import '../models/customer.dart';
import '../widgets/customer_tile.dart';
import '../widgets/empty_state.dart';
import '../widgets/search_field.dart';
import '../widgets/summary_card.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';

/// The first screen:
/// - top: total udhaar ("You will get Rs X from N customers")
/// - search box to find a customer by name
/// - list of customers, sorted by highest balance (or A to Z)
///
/// It is a StatefulWidget because the list changes: it fills in when the
/// customers are loaded, and changes as you search or sort.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// ALL customers loaded from the database (not filtered).
  List<Customer> _customers = [];

  /// What is typed in the search box.
  String _query = '';

  /// The chosen order. Starts with who owes the most.
  CustomerSort _sort = CustomerSort.highestBalance;

  /// True while we are still loading, to show a spinner.
  bool _loading = true;

  /// True if the database could not be read, to show a message.
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    // Load the saved customers once, when the screen opens.
    _loadCustomers();
  }

  /// Reads all customers (not archived ones) and redraws the screen.
  Future<void> _loadCustomers() async {
    try {
      final List<Customer> customers = await CustomerRepository.instance
          .getCustomers();
      // The user may have left the screen while we were loading.
      if (!mounted) return;
      setState(() {
        _customers = customers;
        _loading = false;
        _loadFailed = false;
      });
    } catch (error) {
      // If the database can't be opened, show a message instead of
      // crashing. `debugPrint` writes the real error to the console.
      debugPrint('Could not load customers: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// Opens the empty form. If a customer was saved, reload the list.
  Future<void> _openAddCustomer() async {
    final bool? saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (context) => const CustomerFormScreen()),
    );
    if (saved == true) await _loadCustomers();
  }

  /// Opens a customer's detail screen. They may add entries, edit or
  /// delete there, so always reload when coming back.
  Future<void> _openCustomer(Customer customer) async {
    // Hide the keyboard if the search box was open.
    FocusScope.of(context).unfocus();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerDetailScreen(customer: customer),
      ),
    );
    await _loadCustomers();
  }

  @override
  Widget build(BuildContext context) {
    // The total always counts ALL customers, even while searching.
    // Only customers who owe money are added (advances are skipped).
    final List<Customer> owing = _customers.where((c) => c.owesMoney).toList();
    final int total = owing.fold(0, (sum, c) => sum + c.balancePaisa);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Udhaar Khata'),
        actions: [_buildSortMenu()],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: SummaryCard(total: total, customersOwing: owing.length),
          ),
          // Only show the search box once there are customers to search.
          if (_customers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: SearchField(
                hintText: 'Search customer by name',
                onChanged: (text) => setState(() => _query = text),
              ),
            ),
          // Expanded lets the list take all the space left.
          Expanded(child: _buildList()),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddCustomer,
        icon: const Icon(Icons.person_add),
        label: const Text('Add customer'),
      ),
    );
  }

  /// The sort button in the app bar. Tapping it shows the two choices,
  /// with a tick next to the current one.
  Widget _buildSortMenu() {
    return PopupMenuButton<CustomerSort>(
      icon: const Icon(Icons.sort),
      tooltip: 'Sort',
      initialValue: _sort,
      onSelected: (choice) => setState(() => _sort = choice),
      itemBuilder: (context) => [
        // One menu row for each value of the enum.
        for (final CustomerSort option in CustomerSort.values)
          CheckedPopupMenuItem(
            value: option,
            checked: option == _sort,
            child: Text(option.label),
          ),
      ],
    );
  }

  /// The part under the search box: spinner, a message, or the list.
  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) {
      return const EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load customers',
        message: 'Close the app and open it again.',
      );
    }
    if (_customers.isEmpty) {
      return const EmptyState(
        icon: Icons.people_outline,
        title: 'No customers yet',
        message: 'Tap "Add customer" below to add your first customer.',
      );
    }

    // Filter by the search text and put in the chosen order.
    final List<Customer> shown = searchAndSortCustomers(
      _customers,
      query: _query,
      sort: _sort,
    );
    if (shown.isEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        title: 'No customer named "${_query.trim()}"',
        message: 'Check the spelling, or add them as a new customer.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // e.g. "7 customers · Highest balance first"
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: Text(
            '${shown.length} '
            '${shown.length == 1 ? 'customer' : 'customers'} · ${_sort.label}',
            style: AppTextStyles.label,
          ),
        ),
        Expanded(
          child: ListView.builder(
            // Scrolling the list hides the keyboard.
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            // Space at the bottom so the last row isn't hidden behind
            // the "Add customer" button.
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final Customer customer = shown[index];
              return CustomerTile(
                customer: customer,
                onTap: () => _openCustomer(customer),
              );
            },
          ),
        ),
      ],
    );
  }
}
