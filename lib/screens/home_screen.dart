import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';
import '../services/database_service.dart';
import '../widgets/customer_tile.dart';
import '../widgets/summary_card.dart';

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

  /// TEMPORARY (Milestone 2 only): adds a test customer so you can check
  /// that data survives an app restart. Milestone 3 replaces this with a
  /// real "Add customer" form.
  Future<void> _addTestCustomer() async {
    await DatabaseService.instance.insertCustomer(
      Customer(
        name: 'Test Customer ${_customers.length + 1}',
        phone: '0300-1234567',
        createdAt: DateTime.now(),
      ),
    );
    await _loadCustomers();
  }

  @override
  Widget build(BuildContext context) {
    // Add up every customer's balance. `fold` starts at 0 and adds
    // each customer's balance to the running sum.
    final int total = _customers.fold(0, (sum, c) => sum + c.balance);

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
        onPressed: _addTestCustomer,
        icon: const Icon(Icons.add),
        label: const Text('Test customer'),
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
        return CustomerTile(customer: _customers[index]);
      },
    );
  }
}
