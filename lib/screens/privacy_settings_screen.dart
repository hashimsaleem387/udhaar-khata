import 'package:flutter/material.dart';

import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../models/app_settings.dart';
import '../services/auth_service.dart';
import '../services/screen_security.dart';
import '../services/settings_controller.dart';
import '../widgets/save_settings.dart';

/// Settings for hiding amounts, the app lock and the screenshot block.
/// (Later this becomes one section of the full Settings screen.)
class PrivacySettingsScreen extends StatelessWidget {
  const PrivacySettingsScreen({super.key});

  /// The auto-hide choices, in seconds.
  static const List<int> autoHideChoices = [5, 10, 30, 60];

  @override
  Widget build(BuildContext context) {
    final SettingsController controller = SettingsController.instance;
    final bool canLock = AuthService.instance.isSupportedPlatform;

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & security')),
      // Redraws the switches whenever a setting is saved.
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final AppSettings s = controller.settings;
          return ListView(
            children: [
              _SectionTitle('Amounts'),
              SwitchListTile(
                title: const Text('Hide amounts'),
                subtitle: const Text(
                  'Amounts are blurred. Tap the eye at the top to show all, '
                  'or tap one amount to see it for 3 seconds',
                ),
                value: s.hideAmountsByDefault,
                onChanged: (on) =>
                    saveSettings(context, s.copyWith(hideAmountsByDefault: on)),
              ),
              // A full-width box (not squeezed at the end of a row), so it
              // fits with big text too.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Hide again after',
                  ),
                  initialValue: autoHideChoices.contains(s.autoHideSeconds)
                      ? s.autoHideSeconds
                      : null,
                  onChanged: s.hideAmountsByDefault
                      ? (seconds) => saveSettings(
                          context,
                          s.copyWith(autoHideSeconds: seconds),
                        )
                      : null,
                  items: [
                    for (final int seconds in autoHideChoices)
                      DropdownMenuItem(
                        value: seconds,
                        child: Text('$seconds seconds'),
                      ),
                  ],
                ),
              ),
              SwitchListTile(
                title: const Text('Ask fingerprint / PIN to show amounts'),
                subtitle: Text(
                  canLock
                      ? 'Asked once, then again after you leave the app'
                      : 'Only available in the phone app',
                ),
                value: s.requireAuthToReveal,
                onChanged: canLock && s.hideAmountsByDefault
                    ? (on) => _setProtected(
                        context,
                        on,
                        (value) => s.copyWith(requireAuthToReveal: value),
                      )
                    : null,
              ),
              _SectionTitle('App'),
              SwitchListTile(
                title: const Text('App lock'),
                subtitle: Text(
                  canLock
                      ? 'Fingerprint or phone PIN when the app opens, and '
                            'after 30 seconds away'
                      : 'Only available in the phone app',
                ),
                value: s.appLockEnabled,
                onChanged: canLock
                    ? (on) => _setProtected(
                        context,
                        on,
                        (value) => s.copyWith(appLockEnabled: value),
                      )
                    : null,
              ),
              SwitchListTile(
                title: const Text('Block screenshots'),
                subtitle: Text(
                  ScreenSecurity.isSupported
                      ? 'No screenshots, and a blank preview in recent apps'
                      : 'Only available on Android',
                ),
                value: s.blockScreenshots,
                onChanged: ScreenSecurity.isSupported
                    ? (on) => saveSettings(
                        context,
                        s.copyWith(blockScreenshots: on),
                      )
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Turning on a lock first checks the phone has a screen lock and that
  /// the fingerprint/PIN works, so you can't lock yourself out by mistake.
  /// Turning it off also asks, so someone else can't just switch it off.
  Future<void> _setProtected(
    BuildContext context,
    bool on,
    AppSettings Function(bool value) change,
  ) async {
    final AuthService auth = AuthService.instance;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    if (!await auth.canAuthenticate()) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Set up a screen lock (PIN, pattern or fingerprint) in your '
            'phone settings first.',
          ),
        ),
      );
      return;
    }
    if (!await auth.authenticate('Confirm it is you')) return;
    if (context.mounted) await saveSettings(context, change(on));
  }
}

/// A small grey heading above a group of settings.
class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Text(text, style: AppTextStyles.label),
    );
  }
}
