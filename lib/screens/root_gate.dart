import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/save_problem.dart';
import '../services/settings_controller.dart';
import '../services/sync/shop_sync.dart';
import '../widgets/sync_job.dart';
import 'app_shell.dart';
import 'first_customer_guide.dart';
import 'move_khata_screen.dart';
import 'my_shops_screen.dart';
import 'sign_in_screen.dart';
import '../widgets/empty_state.dart';

/// Decides what the app shows first:
///   * a shop is open → its khata (first the question about the phone's
///     own khata, or the first-customer guide, if needed)
///   * no shop, but this phone has a khata from before → that khata
///   * otherwise → sign in, then "My shops"
class RootGate extends StatefulWidget {
  const RootGate({super.key});

  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> with SyncJob {
  final ShopSync _sync = ShopSync.instance;

  /// "Open now" while the khata is still arriving.
  int? _openedEarly;

  @override
  void initState() {
    super.initState();
    _sync.addListener(_onSync);
  }

  @override
  void dispose() {
    _sync.removeListener(_onSync);
    super.dispose();
  }

  void _onSync() {
    if (!mounted) return;
    // Another khata is opening: close every screen of the old one, so
    // nothing can be saved in the wrong khata.
    if (_sync.isSwitching) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    setState(() {});
    final String? notice = _sync.takeNotice();
    if (notice != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_sync.isPrepared) return const _Waiting('Udhaar Khata');
    if (_sync.isSwitching) return const _Waiting('Opening the khata…');
    if (_sync.openProblem != null || SettingsController.instance.loadFailed) {
      return Scaffold(
        body: SafeArea(
          child: withSpinner(
            EmptyState(
              icon: Icons.error_outline,
              title: 'Your khata could not be opened',
              message: saveProblem(
                _sync.openProblem ?? 'settings',
                'Nothing was deleted. Tap Retry. If it stays like this, '
                'restart the phone. Do not uninstall the app.',
              ),
              actionLabel: 'Retry',
              actionIcon: Icons.refresh,
              onAction: busy ? null : () => run(_sync.reopen),
            ),
          ),
        ),
      );
    }

    // A new key for each khata: its screens start fresh.
    final Widget khata = AppShell(key: ValueKey('khata-${_sync.session}'));

    if (_sync.shop != null) {
      if (!_sync.isLoaded && _openedEarly != _sync.session) {
        return _Waiting(
          'Bringing the khata of ${_sync.shop!.name} to this phone…',
          note: _sync.status == SyncStatus.error
              ? ShopSync.friendlyProblem(_sync.lastError)
              : 'This needs internet, and happens only once.',
          actionLabel: 'Open now, load in the background',
          onAction: () => setState(() => _openedEarly = _sync.session),
          onRetry: busy ? null : () => run(_sync.retrySync),
        );
      }
      if (_sync.askMove && _sync.isLoaded) return const MoveKhataScreen();
      if (_sync.showGuide) return const FirstCustomerGuide();
      return khata;
    }
    if (_sync.phoneHasKhata || !_sync.isSupported) return khata;
    if (!_sync.isStarted) return const _Waiting('Udhaar Khata');
    if (!_sync.isSignedIn) return const SignInScreen();
    return const MyShopsScreen(isFirstScreen: true);
  }
}

/// A quiet page with a spinner and one line of text.
class _Waiting extends StatelessWidget {
  final String text;
  final String? note;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onRetry;

  const _Waiting(
    this.text, {
    this.note,
    this.actionLabel,
    this.onAction,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                CircularProgressIndicator(color: AppColors.primary),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  text,
                  style: AppTextStyles.heading,
                  textAlign: TextAlign.center,
                ),
                if (note != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    note!,
                    style: AppTextStyles.small,
                    textAlign: TextAlign.center,
                  ),
                ],
                if (actionLabel != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  OutlinedButton(
                    onPressed: onRetry,
                    child: const Text('Retry'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
