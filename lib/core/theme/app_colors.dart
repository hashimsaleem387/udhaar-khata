import 'package:flutter/material.dart';

/// Every colour used in Udhaar Khata, for the light AND the dark look.
///
/// Screens must use these names (e.g. `AppColors.gave`) instead of
/// writing `Color(0xFF...)` or `Colors.red` directly. Each name gives
/// the right colour for the look in use: the app calls
/// [AppColors.setDark] when the phone (or the Theme setting) switches
/// between light and dark, and redraws.
///
/// (They are getters, not `const`, because they change with the look:
/// so `const Icon(..., color: AppColors.got)` is not allowed; write
/// `Icon(..., color: AppColors.got)` instead.)
class AppColors {
  // Private constructor: this class only holds colours and should never
  // be created with `AppColors()`.
  AppColors._();

  static bool _dark = false;

  /// True while the dark look is in use.
  static bool get isDark => _dark;

  /// Switches every colour to the dark (true) or light (false) look.
  static void setDark(bool dark) => _dark = dark;

  static Color _pick(int light, int dark) => Color(_dark ? dark : light);

  // ---- Brand (deep teal) ----

  /// Main buttons, links, selected things.
  static Color get primary => _pick(0xFF00695C, 0xFF4DB6AC);

  /// Text and icons ON a primary-coloured button.
  static Color get onPrimary => _pick(0xFFFFFFFF, 0xFF00251F);

  /// Avatar background, light teal tint.
  static Color get primaryLight => _pick(0xFFE0F2F1, 0xFF1C3A37);

  static Color get primaryDark => _pick(0xFF004D40, 0xFF00332B);

  /// The app bar.
  static Color get appBar => _pick(0xFF00695C, 0xFF14201F);

  // ---- Money ----

  /// Red: udhaar given ("You gave").
  static Color get gave => _pick(0xFFC62828, 0xFFEF6C6C);

  /// Green: payment received ("You got"), settled.
  static Color get got => _pick(0xFF2E7D32, 0xFF66BB6A);

  /// Text on a red or green button.
  static Color get onMoney => _pick(0xFFFFFFFF, 0xFF1A0A0A);

  // ---- Surfaces ----

  /// Screen background.
  static Color get background => _pick(0xFFF5F7F8, 0xFF0F1415);

  /// Cards, list background.
  static Color get surface => _pick(0xFFFFFFFF, 0xFF1A2023);

  // ---- Text ----
  static Color get textPrimary => _pick(0xFF1B1F23, 0xFFE7ECEF);
  static Color get textSecondary => _pick(0xFF5F6B76, 0xFF9DAAB4);

  // ---- Lines ----
  static Color get border => _pick(0xFFDCE1E5, 0xFF33404A);
  static Color get divider => _pick(0xFFEEF1F3, 0xFF252E33);

  /// Background of toggles and progress tracks.
  static Color get segmentBg => _pick(0xFFE9EDF0, 0xFF262F34);

  // ---- Customer status dots ----

  /// Amber: payment due in the next few days.
  static Color get dueSoon => _pick(0xFFF9A825, 0xFFFFCA28);

  /// Purple: the customer broke their promise to pay.
  static Color get brokenPromise => _pick(0xFF6A1B9A, 0xFFCE93D8);

  /// Grey: owes money, but nothing is due yet.
  static Color get onTrack => _pick(0xFF90A4AE, 0xFF78909C);

  // ---- Gradients ----

  /// The big "hero" cards (Home total, a customer's balance): deep teal
  /// fading to a slightly brighter teal.
  static LinearGradient get heroGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: _dark
        ? const [Color(0xFF0D3B36), Color(0xFF14524B)]
        : const [Color(0xFF00695C), Color(0xFF00796B)],
  );

  /// Text on a hero card.
  static const Color onHero = Colors.white;

  /// Softer text on a hero card.
  static const Color onHeroSoft = Color(0xCCFFFFFF);

  /// Red and green that read well ON the teal hero card.
  static const Color gaveOnHero = Color(0xFFFFB4AB);
  static const Color gotOnHero = Color(0xFFA5D6A7);
}
