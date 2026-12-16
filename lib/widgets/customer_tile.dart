import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';

class CustomerTile extends StatelessWidget {
  final String name;
  final int amount;

  const CustomerTile({super.key, required this.name, required this.amount});

  @override
  Widget build(BuildContext context) {
    final bool settled = amount == 0;

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryLight,
        child: Text(
          name[0],
          style: const TextStyle(color: AppColors.primary),
        ),
      ),
      title: Text(name),
      trailing: Text(
        'Rs $amount',
        style: TextStyle(
          color: settled ? AppColors.got : AppColors.gave,
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
      ),
    );
  }
}