import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';

class CustomerDetailScreen extends StatelessWidget {
  // F: data for this customer
  final String name;
  final int amount;

  // R: must receive name and amount
  const CustomerDetailScreen({
    super.key,
    required this.name,
    required this.amount,
  });

  // B: what the screen shows
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: AppColors.primaryLight,
              child: Text(
                name[0],
                style: const TextStyle(fontSize: 32, color: AppColors.primary),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              name,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Rs $amount',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: amount == 0 ? AppColors.got : AppColors.gave,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
