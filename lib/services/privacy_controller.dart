import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/utils/money_format.dart';
import '../models/app_settings.dart';
import 'auth_service.dart';
import 'settings_controller.dart';

/// Asks the person to prove who they are; true if they passed.
typedef Authenticator = Future<bool> Function(String reason);

/// Decides whether amounts are showing. Every `MaskedAmount` and
/// `MaskedText` widget listens to this.
///
/// How it works for the person using the app:
/// - Amounts start hidden (when the "Hide amounts" setting is on): each
///   one is a blurred pill with a pretend "Rs 88,888" in it, so not even
///   the number of digits gives anything away.
/// - ONE eye in the app bar shows or hides every amount in the app. They
///   hide again by themselves after the "Hide again after" time.
/// - Tapping a single hidden amount shows just that one for 3 seconds
///   (a "peek"), then it fades back.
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

  // Ids say which part of the app an amount belongs to. Since there is
  // one eye for everything they all show and hide together, but the ids
  // are kept so a screen could be treated differently later.
  static const String totalId = 'total';
  static String customerId(int id) => 'customer:$id';
  static const String remindersId = 'reminders';
  static const String analyticsId = 'analytics';

  /// How long a tapped amount stays visible.
  static const Duration peekTime = Duration(seconds: 3);

  /// Gives the current settings (hide amounts, auto-hide time...).
  final AppSettings Function() readSettings;

  /// Asks for the fingerprint/PIN.
  final Authenticator authenticate;

  /// True while the app bar eye is "open".
  bool _allRevealed = false;

  /// Hides everything again after the auto-hide time.
  Timer? _timer;

  /// Goes up every time everything is hidden (eye closed, timer, app
  /// went to the background). A peeking amount sees the change and
  /// hides itself too.
  int _hideCount = 0;

  /// True after the fingerprint/PIN was given once. It is forgotten when
  /// the app goes to the background, so it is asked again next time.
  bool _authPassed = false;

  /// False when the "Hide amounts" setting is off: then everything
  /// always shows and no eye button appears.
  bool get enabled => readSettings().hideAmountsByDefault;

  /// Is the app bar eye open?
  bool get allRevealed => _allRevealed;

  int get hideCount => _hideCount;

  /// Should amounts show right now? (A peek is handled by the widget.)
  bool isRevealed([String? id]) => !enabled || _allRevealed;

  /// For short messages ("Udhaar given: Rs 1,200 saved"): the amount with
  /// [before] in front, or nothing while amounts are hidden, so a
  /// message never shows what the blur is hiding.
  String moneyIfShown(int paisa, [String before = " "]) =>
      isRevealed() ? "$before${formatMoney(paisa)}" : "";

  /// The app bar eye: show everything, or hide it again.
  Future<void> toggleAll() async {
    if (_allRevealed) {
      hideAll();
    } else {
      await revealAll();
    }
  }

  /// Shows every amount (after the fingerprint/PIN, if that setting is
  /// on). Returns false if the person didn't pass the check.
  Future<bool> revealAll() async {
    if (!await _passAuth()) return false;
    _allRevealed = true;
    _timer?.cancel();
    final int seconds = readSettings().autoHideSeconds;
    // 0 = never hide automatically.
    if (seconds > 0) _timer = Timer(Duration(seconds: seconds), hideAll);
    notifyListeners();
    return true;
  }

  /// Hides every amount, including any that are being peeked at.
  void hideAll() {
    _allRevealed = false;
    _timer?.cancel();
    _timer = null;
    _hideCount++;
    notifyListeners();
  }

  /// May one amount be peeked at? Asks for the fingerprint/PIN when that
  /// setting is on (only once until the app goes to the background).
  Future<bool> allowPeek() => _passAuth();

  /// Called when the app goes to the background: hide everything and
  /// ask for the fingerprint/PIN again next time.
  void onAppHidden() {
    _authPassed = false;
    hideAll();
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
    _timer?.cancel();
    super.dispose();
  }
}
