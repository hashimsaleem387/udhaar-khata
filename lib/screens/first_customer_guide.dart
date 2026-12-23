import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../services/sync/shop_sync.dart';
import 'backup_screen.dart';
import 'customer_form_screen.dart';

/// Shown once in a new, empty shop: three short steps, then the form for
/// the first customer.
class FirstCustomerGuide extends StatelessWidget {
  const FirstCustomerGuide({super.key});

  Future<void> _open(BuildContext context, Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute<Object?>(builder: (_) => screen),
    );
    // Came back with a customer (or a restored khata)? Then we are done.
    await ShopSync.instance.closeGuideIfUsed();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            const SizedBox(height: AppSpacing.lg),
            Text('Your shop is ready', style: AppTextStyles.title),
            const SizedBox(height: AppSpacing.sm),
            Text('Start in three steps:', style: AppTextStyles.body),
            const SizedBox(height: AppSpacing.lg),
            const _Step(
              '1',
              'Add a customer',
              'Their name, and their phone number for WhatsApp reminders.',
            ),
            const _Step(
              '2',
              'Write the udhaar',
              'Tap Quick add, choose the customer and type the amount.',
            ),
            const _Step(
              '3',
              'Write the payment',
              'When they pay, use Quick add again. The balance is worked out '
                  'for you.',
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: () => _open(context, const CustomerFormScreen()),
              icon: const Icon(Icons.person_add),
              label: const Text('Add the first customer'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: () => _open(context, const BackupScreen()),
              icon: const Icon(Icons.restore),
              label: const Text('I have a backup file'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: ShopSync.instance.closeGuide,
              child: const Text('Later'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final String number;
  final String title;
  final String text;

  const _Step(this.number, this.title, this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: AppColors.primaryLight,
            child: Text(
              number,
              style: AppTextStyles.bodyBold.copyWith(color: AppColors.primary),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.bodyBold),
                Text(text, style: AppTextStyles.small),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
