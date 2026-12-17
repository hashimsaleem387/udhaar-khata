import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';
import '../screens/customer_detail_screen.dart';
import 'customer_avatar.dart';

/// One row in the customer list: avatar, name, phone and balance.
/// Tapping the row opens that customer's detail screen.
class CustomerTile extends StatelessWidget {
  final Customer customer;

  const CustomerTile({super.key, required this.customer});

  @override
  Widget build(BuildContext context) {
    // Read the phone into a local variable so Dart knows it can't change
    // between the null check and the use below.
    final String? phone = customer.phone;

    return ListTile(
      leading: CustomerAvatar(customer: customer),
      title: Text(customer.name, style: AppTextStyles.bodyBold),
      // Only show the phone line if the customer has a phone number.
      subtitle: phone == null ? null : Text(phone, style: AppTextStyles.small),
      trailing: Text(
        'Rs ${customer.balance}',
        // Green when settled (owes nothing), red when they owe money.
        style: AppTextStyles.amount.copyWith(
          color: customer.isSettled ? AppColors.got : AppColors.gave,
        ),
      ),
      onTap: () {
        // Open the detail screen and pass the whole customer to it.
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => CustomerDetailScreen(customer: customer),
          ),
        );
      },
    );
  }
}
