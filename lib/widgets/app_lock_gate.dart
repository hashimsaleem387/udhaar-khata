import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../services/auth_service.dart';
import '../services/settings_controller.dart';

/// Covers the whole app with a lock screen when "App lock" is on:
/// - when the app opens, and
/// - when it comes back after more than [relockAfter] in the background.
///
/// The short grace time means popping over to WhatsApp to send a
/// reminder doesn't make you unlock again every time.
class AppLockGate extends StatefulWidget {
  /// The app itself (everything under the lock screen).
  final Widget child;

  const AppLockGate({super.key, required this.child});

  /// How long the app may be in the background before it locks again.
  static const Duration relockAfter = Duration(seconds: 30);

  /// True while the lock screen is showing. Other code (e.g. a tapped
  /// notification) can wait for it to become false.
  static final ValueNotifier<bool> isLocked = ValueNotifier(false);

  /// Finishes straight away when unlocked, otherwise after unlocking.
  static Future<void> waitUntilUnlocked() async {
    if (!isLocked.value) return;
    final Completer<void> unlocked = Completer();
    void check() {
      if (!isLocked.value && !unlocked.isCompleted) unlocked.complete();
    }

    isLocked.addListener(check);
    await unlocked.future;
    isLocked.removeListener(check);
  }

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  final AuthService _auth = AuthService.instance;

  /// Watches the app going to and coming back from the background.
  late final AppLifecycleListener _lifecycle;

  /// True while the lock screen is showing. Setting it also updates
  /// `AppLockGate.isLocked` for the rest of the app.
  late bool _lockedValue;
  bool get _locked => _lockedValue;
  set _locked(bool value) {
    _lockedValue = value;
    AppLockGate.isLocked.value = value;
  }

  /// When the app went to the background (null while it is in front).
  DateTime? _hiddenAt;

  bool get _lockEnabled =>
      SettingsController.instance.settings.appLockEnabled &&
      _auth.isSupportedPlatform;

  @override
  void initState() {
    super.initState();
    _locked = _lockEnabled;
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    // Ask straight away when the app opens locked.
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onHide() {
    // The fingerprint/PIN screen itself hides our app; ignore that.
    if (_auth.isAuthenticating) return;
    _hiddenAt = DateTime.now();
  }

  void _onShow() {
    final DateTime? hiddenAt = _hiddenAt;
    _hiddenAt = null;
    if (hiddenAt == null || !_lockEnabled || _locked) return;
    if (DateTime.now().difference(hiddenAt) > AppLockGate.relockAfter) {
      setState(() => _locked = true);
      _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_auth.isAuthenticating) return; // already asking
    final bool passed = await _auth.authenticate('Unlock Udhaar Khata');
    if (passed && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    // A Stack puts the lock screen ON TOP of the app. The app stays
    // underneath, so you come back to the same screen after unlocking.
    return Stack(
      children: [
        widget.child,
        if (_locked) Positioned.fill(child: _LockScreen(onUnlock: _unlock)),
      ],
    );
  }
}

/// What you see while the app is locked.
class _LockScreen extends StatelessWidget {
  final VoidCallback onUnlock;

  const _LockScreen({required this.onUnlock});

  @override
  Widget build(BuildContext context) {
    // Material (not Scaffold): this sits above the app's navigator.
    return Material(
      color: AppColors.primary,
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.lock_outline,
                size: 64,
                color: AppColors.surface,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Udhaar Khata is locked',
                style: AppTextStyles.heading.copyWith(color: AppColors.surface),
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton.icon(
                onPressed: onUnlock,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
