import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import 'privacy_settings_screen.dart';
import 'reminder_rules_screen.dart';
import 'shop_details_screen.dart';
import 'templates_screen.dart';

/// The Settings tab: shop details, due dates and reminder rules, message
/// templates, and privacy & security. Backup comes in a later update.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String subtitle, Widget screen) {
      return ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (context) => screen),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          tile(
            Icons.storefront_outlined,
            'Shop details',
            'Name, phone and payment details used in messages',
            const ShopDetailsScreen(),
          ),
          tile(
            Icons.rule,
            'Due dates & reminder rules',
            'Days to pay, grace days, automatic reminders, receipts',
            const ReminderRulesScreen(),
          ),
          tile(
            Icons.message_outlined,
            'Message templates',
            'Edit the reminder messages',
            const TemplatesScreen(),
          ),
          tile(
            Icons.shield_outlined,
            'Privacy & security',
            'Hide amounts, app lock, block screenshots',
            const PrivacySettingsScreen(),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              'Backup and restore are coming in a later update.',
              style: AppTextStyles.small,
            ),
          ),
        ],
      ),
    );
  }
}
