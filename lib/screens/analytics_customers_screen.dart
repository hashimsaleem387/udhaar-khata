import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/customer.dart';
import '../services/analytics_service.dart';
import '../services/privacy_controller.dart';
import '../services/scoring_service.dart';
import '../widgets/privacy_eye_button.dart';
import '../widgets/customer_avatar.dart';
import '../widgets/empty_state.dart';
import '../widgets/masked_amount.dart';
import '../widgets/masked_text.dart';
import '../widgets/trust_badge.dart';
import 'bulk_reminder_screen.dart';
import 'customer_detail_screen.dart';

/// A list of customers from Analytics (an aging bucket, a group, an
/// action list...). Tap one to open their khata, or remind them all.
class AnalyticsCustomersScreen extends StatelessWidget {
  final String title;

  /// Who is in the list, in the order to show them.
  final List<int> customerIds;

  /// A short reason under each name, e.g. "12 days overdue". Optional.
  final Map<int, String> details;
  final AnalyticsReport report;

  const AnalyticsCustomersScreen({
    super.key,
    required this.title,
    required this.customerIds,
    required this.report,
    this.details = const {},
  });

  @override
  Widget build(BuildContext context) {
    final List<Customer> customers = [
      for (final int id in customerIds)
        if (report.customers[id] case final Customer c) c,
    ];
    final bool anyoneOwes = customers.any(
      (c) => (report.scores[c.id]?.metrics.balancePaisa ?? 0) > 0,
    );
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: const [PrivacyEyeButton()]),
      body: customers.isEmpty
          ? const EmptyState(
              icon: Icons.people_outline,
              title: 'Nobody here',
              message: 'Good news!',
            )
          : ListView.builder(
              itemCount: customers.length,
              itemBuilder: (context, index) => _row(context, customers[index]),
            ),
      bottomNavigationBar: anyoneOwes
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: ElevatedButton.icon(
                  onPressed: () => openBulkReminders(
                    context,
                    title: title,
                    customerIds: customerIds,
                  ),
                  icon: const Icon(Icons.campaign_outlined),
                  label: const Text('Remind all in this list'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _row(BuildContext context, Customer customer) {
    final CustomerScores? scores = report.scores[customer.id];
    final int balance = scores?.metrics.balancePaisa ?? 0;
    final String? detail = details[customer.id];
    return ListTile(
      leading: CustomerAvatar(customer: customer),
      title: Text(customer.name, style: AppTextStyles.bodyBold),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (detail != null)
            MaskedText(
              detail,
              id: PrivacyController.analyticsId,
              style: AppTextStyles.small,
            ),
          if (scores != null) ...[
            const SizedBox(height: 4),
            TrustBadge(trust: scores.trust, showScore: true),
          ],
        ],
      ),
      // Very big text: the amount shrinks, so the name keeps its space.
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MaskedAmount(
            amountPaisa: balance.abs(),
            id: PrivacyController.analyticsId,
            style: AppTextStyles.amount.copyWith(
              color: balance > 0 ? AppColors.gave : AppColors.got,
            ),
          ),
        ),
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (context) => CustomerDetailScreen(customer: customer),
        ),
      ),
    );
  }
}

/// Opens bulk reminders with this list ready ("Remind all in this
/// list"). Customers who have paid up are left out there.
void openBulkReminders(
  BuildContext context, {
  required String title,
  required List<int> customerIds,
}) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) =>
          BulkReminderScreen(presetTitle: title, presetIds: customerIds),
    ),
  );
}
