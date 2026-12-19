import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';

/// The round circle with the customer's initials ("ZK").
///
/// Used in the customer list (small) and on the detail screen (big),
/// so it lives in its own widget instead of being written twice.
class CustomerAvatar extends StatelessWidget {
  final Customer customer;

  /// Size of the circle. 20 is the normal list size.
  final double radius;

  const CustomerAvatar({super.key, required this.customer, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.primaryLight,
      child: Text(
        customer.initials,
        // The letters grow with the circle (two letters need a bit less).
        style: AppTextStyles.bodyBold.copyWith(
          color: AppColors.primary,
          fontSize: radius * (customer.initials.length > 1 ? 0.65 : 0.8),
        ),
      ),
    );
  }
}
