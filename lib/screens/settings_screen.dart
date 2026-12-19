import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import 'privacy_settings_screen.dart';

/// The Settings tab. For now it opens Privacy & security; shop details,
/// due-date rules, backup and more are added in a later update.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.shield_outlined),
            title: const Text('Privacy & security'),
            subtitle: const Text('Hide amounts, app lock, block screenshots'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const PrivacySettingsScreen(),
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              'Shop details, due-date rules and backup are coming in a '
              'later update.',
              style: AppTextStyles.small,
            ),
          ),
        ],
      ),
    );
  }
}
