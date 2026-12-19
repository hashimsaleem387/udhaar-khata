import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_settings.dart';
import 'auth_service.dart';
import 'settings_controller.dart';

/// Asks the person to prove who they are; true if they passed.
typedef Authenticator = Future<bool> Function(String reason);

/// Remembers which amounts are showing, like the eye on the Easypaisa
/// balance. Every `MaskedAmount` widget listens to this.
///
/// Each amount has an id, e.g. "total" or "customer:5". Amounts with the
/// same id show and hide together: a customer's balance and their entries
/// share "customer:5".
///
/// - Hidden by default (when the "Hide amounts" setting is on).
/// - Tapping an eye shows that id; it hides again after the auto-hide time.
/// - "Show all" shows everything (also auto-hides).
/// - Going to the background hides everything at once.
class PrivacyController extends ChangeNotifier {
  PrivacyController({
    required this.readSettings,
    required this.authenticate,
    Listenable? settingsChanges,
  }) {
    // When a setting changes (e.g. "Hide amounts" turned off), redraw.
    settingsChanges?.addListener(notifyListeners);
  }

  /// The one copy the app uses.
  static final PrivacyController instance = PrivacyController(
    readSettings: () => SettingsController.instance.settings,
    authenticate: AuthService.instance.authenticate,
    settingsChanges: SettingsController.instance,
  );

  /// The id of the "Total Udhaar Outstanding" amounts on the home screen.
  static const String totalId = 'total';

  /// The id of one customer's amounts.
  static String customerId(int id) => 'customer:$id';

  /// The amounts in the Reminders screens (one eye for all of them).
  static const String remindersId = 'reminders';

  /// Every amount on the Analytics tab (one eye for all of them).
  static const String analyticsId = 'analytics';

  /// Gives the current settings (hide amounts, auto-hide time...).
  final AppSettings Function() readSettings;

  /// Asks for the fingerprint/PIN.
  final Authenticator authenticate;

  /// The ids that are showing right now.
  final Set<String> _revealed = {};

  /// True after "Show all".
  bool _allRevealed = false;

  /// One auto-hide timer per id ('*' is the "Show all" timer).
  final Map<String, Timer> _timers = {};

  /// True after the fingerprint/PIN was given once. It is forgotten when
  /// the app goes to the background, so it is asked again next time.
  bool _authPassed = false;

  /// False when the "Hide amounts" setting is off: then everything
  /// always shows and no eye buttons appear.
  bool get enabled => readSettings().hideAmountsByDefault;

  bool get allRevealed => _allRevealed;

  /// Should the amount with this id be shown right now?
  bool isRevealed(String id) =>
      !enabled || _allRevealed || _revealed.contains(id);

  /// What an eye button does: show the amount, or hide it again.
  /// While "Show all" is on, tapping any eye hides everything.
  Future<void> toggle(String id) async {
    if (_allRevealed) {
      hideAll();
    } else if (_revealed.contains(id)) {
      hide(id);
    } else {
      await reveal(id);
    }
  }

  /// Shows one id (after the fingerprint/PIN, if that setting is on).
  /// Returns false if the person didn't pass the check.
  Future<bool> reveal(String id) async {
    if (!await _passAuth()) return false;
    _revealed.add(id);
    _startTimer(id, () => _revealed.remove(id));
    notifyListeners();
    return true;
  }

  /// Hides one id.
  void hide(String id) {
    _revealed.remove(id);
    _timers.remove(id)?.cancel();
    notifyListeners();
  }

  /// "Show all".
  Future<bool> revealAll() async {
    if (!await _passAuth()) return false;
    _allRevealed = true;
    _startTimer('*', () => _allRevealed = false);
    notifyListeners();
    return true;
  }

  /// "Hide all".
  void hideAll() {
    _allRevealed = false;
    _revealed.clear();
    for (final Timer timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    notifyListeners();
  }

  /// Called when the app goes to the background: hide everything and
  /// ask for the fingerprint/PIN again next time.
  void onAppHidden() {
    _authPassed = false;
    hideAll();
  }

  /// Starts (or restarts) the auto-hide timer for one id.
  void _startTimer(String key, VoidCallback onEnd) {
    _timers.remove(key)?.cancel();
    final int seconds = readSettings().autoHideSeconds;
    if (seconds <= 0) return; // 0 = never hide automatically
    _timers[key] = Timer(Duration(seconds: seconds), () {
      _timers.remove(key);
      onEnd();
      notifyListeners();
    });
  }

  /// Before sharing a PDF or CSV (they show every amount): asks for the
  /// fingerprint/PIN when that setting is on. True = go ahead.
  Future<bool> confirmBeforeSharing() => _passAuth();

  Future<bool> _passAuth() async {
    if (!readSettings().requireAuthToReveal || _authPassed) return true;
    _authPassed = await authenticate('Confirm it is you to show amounts');
    return _authPassed;
  }

  @override
  void dispose() {
    for (final Timer timer in _timers.values) {
      timer.cancel();
    }
    super.dispose();
  }
}
