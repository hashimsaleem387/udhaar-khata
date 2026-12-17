import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';
import '../services/database_service.dart';
import '../widgets/customer_tile.dart';
import '../widgets/summary_card.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';

/// The first screen: total udhaar at the top, list of customers below.
///
/// It is a StatefulWidget because the list changes: it starts empty,
/// then fills in when the customers are loaded from the database.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Customers loaded from the database.
  List<Customer> _customers = [];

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

  /// Reads all customers from the database and redraws the screen.
  Future<void> _loadCustomers() async {
    try {
      final List<Customer> customers = await DatabaseService.instance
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

  /// Opens a customer's detail screen. They may edit or delete the
  /// customer there, so always reload when coming back.
  Future<void> _openCustomer(Customer customer) async {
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
    // Add up what customers owe you. `fold` starts at 0 and adds each
    // balance to the running sum. Advances (negative balances) are
    // skipped, so one customer's advance doesn't hide another's udhaar.
    final int total = _customers.fold(
      0,
      (sum, c) => c.owesMoney ? sum + c.balance : sum,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Udhaar Khata')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SummaryCard(total: total),
          ),
          // Expanded lets the list take all the space left below the card.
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

  /// The part under the card: a spinner, an empty message, or the list.
  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) {
      return Center(
        child: Text('Could not load customers', style: AppTextStyles.small),
      );
    }
    if (_customers.isEmpty) {
      return Center(
        child: Text('No customers yet', style: AppTextStyles.small),
      );
    }
    return ListView.builder(
      itemCount: _customers.length,
      itemBuilder: (context, index) {
        final Customer customer = _customers[index];
        return CustomerTile(
          customer: customer,
          onTap: () => _openCustomer(customer),
        );
      },
    );
  }
}
