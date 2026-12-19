import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/pakistani_phone.dart';
import '../models/customer.dart';
import '../models/scores.dart';
import '../services/customer_status.dart';
import '../services/privacy_controller.dart';
import 'customer_avatar.dart';
import 'masked_amount.dart';
import 'status_badge.dart';
import 'status_dot.dart';
import 'trust_badge.dart';

/// One row in the customer list: avatar with a status dot, name, phone,
/// last activity, and the balance behind its own eye.
///
/// The row doesn't decide what happens on tap: the screen passes `onTap`.
/// That way the home screen can open the detail screen AND reload the
/// list when the user comes back.
class CustomerTile extends StatelessWidget {
  final Customer customer;

  /// The coloured dot: cleared, due soon, overdue...
  final CustomerStatus status;

  /// What to do when the row is tapped.
  final VoidCallback onTap;

  /// Also show the status in words ("Overdue") under the name.
  /// The Customers Directory uses this; Home only shows the dot.
  final bool showStatusBadge;

  /// The trust tier badge (A … E) next to the status. Null = not shown.
  final TrustScore? trust;

  const CustomerTile({
    super.key,
    required this.customer,
    required this.status,
    required this.onTap,
    this.showStatusBadge = false,
    this.trust,
  });

  @override
  Widget build(BuildContext context) {
    // Read these into local variables so Dart knows they can't change
    // between the null check and the use below.
    final String? phone = customer.phone;
    final DateTime? lastActivity = customer.lastActivityAt;

    // e.g. "0300-1234567 · last entry 3 days ago"
    final String details = [
      if (phone != null) PakistaniPhone.display(phone),
      if (lastActivity != null)
        'last entry ${formatRelativeDay(lastActivity, DateTime.now())}',
    ].join(' · ');

    return ListTile(
      // The status dot sits on the bottom-right corner of the avatar.
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          CustomerAvatar(customer: customer),
          Positioned(right: -2, bottom: -2, child: StatusDot(status: status)),
        ],
      ),
      title: Text(customer.name, style: AppTextStyles.bodyBold),
      subtitle: _buildSubtitle(details),
      trailing: MaskedAmount(
        // `.abs()` hides the minus sign of an advance (-200 -> 200).
        amountPaisa: customer.balancePaisa.abs(),
        id: PrivacyController.customerId(customer.id!),
        // Red when they owe you; green when settled or paid in advance.
        style: AppTextStyles.amount.copyWith(
          color: customer.owesMoney ? AppColors.gave : AppColors.got,
        ),
      ),
      onTap: onTap,
    );
  }

  /// The line(s) under the name: details, and the badge if wanted.
  Widget? _buildSubtitle(String details) {
    final Widget? text = details.isEmpty
        ? null
        : Text(details, style: AppTextStyles.small);
    if (!showStatusBadge) return text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // `?text` = put it in the list only if it is not null.
        ?text,
        const SizedBox(height: 4),
        Row(
          children: [
            StatusBadge(status: status),
            if (trust != null) ...[
              const SizedBox(width: 6),
              TrustBadge(trust: trust!),
            ],
          ],
        ),
      ],
    );
  }
}
