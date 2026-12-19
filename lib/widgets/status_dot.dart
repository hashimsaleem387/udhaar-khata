import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../services/customer_status.dart';

/// A small coloured dot that shows a customer's status at a glance:
/// green = cleared, grey = not due yet, amber = due soon,
/// red = overdue, purple = broke a promise.
class StatusDot extends StatelessWidget {
  final CustomerStatus status;
  final double size;

  const StatusDot({super.key, required this.status, this.size = 12});

  /// The colour for each status.
  static Color colorOf(CustomerStatus status) {
    switch (status) {
      case CustomerStatus.cleared:
        return AppColors.got;
      case CustomerStatus.onTrack:
        return AppColors.onTrack;
      case CustomerStatus.dueSoon:
        return AppColors.dueSoon;
      case CustomerStatus.overdue:
        return AppColors.gave;
      case CustomerStatus.brokenPromise:
        return AppColors.brokenPromise;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Semantics: screen readers say "Overdue" instead of nothing.
    return Semantics(
      label: status.label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colorOf(status),
          shape: BoxShape.circle,
          // A white ring so the dot stands out on top of the avatar.
          border: Border.all(color: AppColors.surface, width: 2),
        ),
      ),
    );
  }
}
