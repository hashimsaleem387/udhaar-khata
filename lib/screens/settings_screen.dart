import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/app_settings.dart';
import '../services/settings_controller.dart';
import 'backup_screen.dart';
import 'my_shops_screen.dart';
import 'privacy_settings_screen.dart';
import 'reminder_rules_screen.dart';
import 'shop_details_screen.dart';
import 'shop_sync_screen.dart';
import 'templates_screen.dart';
import '../widgets/save_settings.dart';
import '../widgets/try_or_tell.dart';

/// The Settings tab: shop details, due dates and reminder rules, message
/// templates, privacy & security, and backup & restore.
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
            Icons.store_outlined,
            'My shops',
            'Open another shop, create one or join one',
            const MyShopsScreen(),
          ),
          tile(
            Icons.groups_2_outlined,
            'Shop & staff',
            'Staff, join code and sync',
            const ShopSyncScreen(),
          ),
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
          tile(
            Icons.cloud_upload_outlined,
            'Backup & restore',
            'Save all data to a file, or bring it back',
            const BackupScreen(),
          ),
          ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: const Text('Privacy policy'),
            subtitle: const Text('What the app keeps, and how to delete it'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => tryOrTell(
              ScaffoldMessenger.of(context),
              () async {
                final bool opened = await launchUrl(
                  Uri.parse(AppConfig.privacyPolicyUrl),
                  mode: LaunchMode.externalApplication,
                );
                if (!opened) throw StateError('No browser opened');
              },
              problem: 'Could not open the page. Check the internet.',
            ),
          ),
          const Divider(),
          const _LookPicker(),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              'In a shop, your khata is also kept safe in the cloud. Without '
              'a shop, everything stays on this phone: make a backup now and '
              'then.',
              style: AppTextStyles.small,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Look: Same as phone | Light | Dark". Changes straight away.
class _LookPicker extends StatelessWidget {
  const _LookPicker();

  @override
  Widget build(BuildContext context) {
    final SettingsController controller = SettingsController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Look', style: AppTextStyles.label),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<ThemeChoice>(
              segments: [
                for (final ThemeChoice c in ThemeChoice.values)
                  ButtonSegment(
                    value: c,
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(c.label, maxLines: 1),
                    ),
                    icon: Icon(switch (c) {
                      ThemeChoice.phone => Icons.phone_android,
                      ThemeChoice.light => Icons.light_mode_outlined,
                      ThemeChoice.dark => Icons.dark_mode_outlined,
                    }),
                  ),
              ],
              selected: {controller.settings.theme},
              showSelectedIcon: false,
              onSelectionChanged: (s) => saveSettings(
                context,
                controller.settings.copyWith(theme: s.first),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
