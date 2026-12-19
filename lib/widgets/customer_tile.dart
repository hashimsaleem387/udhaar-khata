import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/customer.dart';
import 'customer_avatar.dart';

/// One row in the customer list: avatar, name, phone and balance.
///
/// The row doesn't decide what happens on tap: the screen passes `onTap`.
/// That way the home screen can open the detail screen AND reload the
/// list when the user comes back.
class CustomerTile extends StatelessWidget {
  final Customer customer;

  /// What to do when the row is tapped.
  final VoidCallback onTap;

  const CustomerTile({super.key, required this.customer, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // Read the phone into a local variable so Dart knows it can't change
    // between the null check and the use below.
    final String? phone = customer.phone;

    return ListTile(
      leading: CustomerAvatar(customer: customer),
      title: Text(customer.name, style: AppTextStyles.bodyBold),
      // Only show the phone line if the customer has a phone number.
      subtitle: phone == null
          ? null
          : Text(PakistaniPhone.display(phone), style: AppTextStyles.small),
      trailing: Text(
        // `.abs()` hides the minus sign of an advance (-200 -> 200).
        formatMoney(customer.balancePaisa.abs()),
        // Red when they owe you; green when settled or paid in advance.
        style: AppTextStyles.amount.copyWith(
          color: customer.owesMoney ? AppColors.gave : AppColors.got,
        ),
      ),
      onTap: onTap,
    );
  }
}
