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

  /// True = the circle "flies" from the customer list into the khata
  /// when it opens (a Hero animation). Only the list tile and the khata
  /// header use it: two flying circles for the same customer on one
  /// screen would clash.
  final bool hero;

  const CustomerAvatar({
    super.key,
    required this.customer,
    this.radius = 20,
    this.hero = false,
  });

  /// The name that links the list circle to the khata circle.
  static String heroTag(int? customerId) => 'customer-avatar-$customerId';

  @override
  Widget build(BuildContext context) {
    // Each customer has their own soft colour (from their name).
    final colors = AppColors.avatar(customer.name);
    final Widget circle = CircleAvatar(
      radius: radius,
      backgroundColor: colors.background,
      child: Text(
        customer.initials,
        // The letters grow with the circle (two letters need a bit less).
        style: AppTextStyles.bodyBold.copyWith(
          color: colors.letters,
          fontSize: radius * (customer.initials.length > 1 ? 0.65 : 0.8),
        ),
      ),
    );
    if (!hero || customer.id == null) return circle;
    return Hero(
      tag: heroTag(customer.id),
      // Material: the letters keep their normal look while flying.
      child: Material(type: MaterialType.transparency, child: circle),
    );
  }
}
