import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import 'package:udhaar_khata/widgets/customer_tile.dart';

// Fake data for now. In Week 3 it will come from Firebase.
const List<Map<String, dynamic>> customers = [
  {'name': 'Zahid Khan', 'udhaar': 12400},
  {'name': 'Mehr Bibi', 'udhaar': 4567},
  {'name': 'Ali Raza', 'udhaar': 1500},
  {'name': 'Usman Shah', 'udhaar': 980},
  {'name': 'Faizan Ahmed', 'udhaar': 650},
  {'name': 'Hamza Iqbal', 'udhaar': 320},
  {'name': 'Malik Tariq', 'udhaar': 0},
];

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    int total = 0;
    for (final c in customers) {
      total += c['udhaar'] as int;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Udhaar Khata')),
      body: Column(
        children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('You will get', style: TextStyle(fontSize: 15)),
                  Text(
                    'Rs $total',
                    style: const TextStyle(
                      color: AppColors.gave,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: customers.length,
              itemBuilder: (context, index) {
                final customer = customers[index];
                return CustomerTile(
                  name: customer['name'],
                  amount: customer['udhaar'],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
