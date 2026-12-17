import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../models/customer.dart';
import '../widgets/customer_tile.dart';
import '../widgets/summary_card.dart';

// Fake data for now. Milestone 2 replaces it with data saved on the phone.
const List<Customer> customers = [
  Customer(id: '1', name: 'Zahid Khan', phone: '0300-1234567', balance: 12400),
  Customer(id: '2', name: 'Mehr Bibi', phone: '0312-7654321', balance: 4567),
  Customer(id: '3', name: 'Ali Raza', balance: 1500),
  Customer(id: '4', name: 'Usman Shah', phone: '0333-1112223', balance: 980),
  Customer(id: '5', name: 'Faizan Ahmed', balance: 650),
  Customer(id: '6', name: 'Hamza Iqbal', phone: '0345-9998887', balance: 320),
  Customer(id: '7', name: 'Malik Tariq', balance: 0),
];

/// The first screen: total udhaar at the top, list of customers below.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Add up every customer's balance. `fold` starts at 0 and adds
    // each customer's balance to the running sum.
    final int total = customers.fold(0, (sum, c) => sum + c.balance);

    return Scaffold(
      appBar: AppBar(title: const Text('Udhaar Khata')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SummaryCard(total: total),
          ),
          // Expanded lets the list take all the space left below the card.
          Expanded(
            child: ListView.builder(
              itemCount: customers.length,
              itemBuilder: (context, index) {
                return CustomerTile(customer: customers[index]);
              },
            ),
          ),
        ],
      ),
    );
  }
}
