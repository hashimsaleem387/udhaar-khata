import 'package:flutter/material.dart';

/// Every colour used in Udhaar Khata.
///
/// Screens must use these names (e.g. `AppColors.gave`) instead of
/// writing `Color(0xFF...)` or `Colors.red` directly.
class AppColors {
  // Private constructor: this class only holds constants and
  // should never be created with `AppColors()`.
  AppColors._();

  // Brand (deep teal)
  /// AppBar, main buttons.
  static const Color primary = Color(0xFF00695C);

  /// Avatar background, text on teal.
  static const Color primaryLight = Color(0xFFE0F2F1);
  static const Color primaryDark = Color(0xFF004D40);

  // Money
  /// Red: udhaar given ("You gave").
  static const Color gave = Color(0xFFC62828);

  /// Green: payment received ("You got"), settled.
  static const Color got = Color(0xFF2E7D32);

  // Surfaces
  /// Screen background.
  static const Color background = Color(0xFFF5F7F8);

  /// Cards, list background.
  static const Color surface = Color(0xFFFFFFFF);

  // Text
  static const Color textPrimary = Color(0xFF1B1F23);
  static const Color textSecondary = Color(0xFF5F6B76);

  // Lines
  static const Color border = Color(0xFFDCE1E5);
  static const Color divider = Color(0xFFEEF1F3);

  /// Background of the "You gave / You got" toggle.
  static const Color segmentBg = Color(0xFFE9EDF0);

  // Customer status dots
  /// Amber: payment due in the next few days.
  static const Color dueSoon = Color(0xFFF9A825);

  /// Purple: the customer broke their promise to pay.
  static const Color brokenPromise = Color(0xFF6A1B9A);

  /// Grey: owes money, but nothing is due yet.
  static const Color onTrack = Color(0xFF90A4AE);
}
