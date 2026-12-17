import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';
import '../widgets/customer_avatar.dart';

/// Shows one customer: avatar, name, phone and how much they owe.
class CustomerDetailScreen extends StatelessWidget {
  // F: data for this customer
  final Customer customer;

  // R: must receive the customer to show
  const CustomerDetailScreen({super.key, required this.customer});

  // B: what the screen shows
  @override
  Widget build(BuildContext context) {
    final String? phone = customer.phone;

    return Scaffold(
      appBar: AppBar(title: Text(customer.name)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CustomerAvatar(customer: customer, radius: 40),
              const SizedBox(height: AppSpacing.md),
              Text(
                customer.name,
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
                'Rs ${customer.balance}',
                // Green when settled, red when they owe money.
                style: AppTextStyles.amountLarge.copyWith(
                  color: customer.isSettled ? AppColors.got : AppColors.gave,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
