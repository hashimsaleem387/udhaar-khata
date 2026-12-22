import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Every text style used in the app, all in the Inter font.
///
/// They are getters: the colour follows the light or dark look in use
/// (see AppColors). Each style is made once per look and then reused.
class AppTextStyles {
  AppTextStyles._();

  /// Makes every digit the same width, so amounts line up in a column.
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  /// Styles already made, so GoogleFonts is not called on every frame.
  static final Map<String, TextStyle> _made = {};

  static TextStyle _inter(
    String name,
    double size,
    FontWeight weight,
    Color color, {
    bool tabular = false,
  }) {
    return _made.putIfAbsent(
      '$name-${AppColors.isDark}',
      () => GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular ? _tabular : null,
      ),
    );
  }

  static TextStyle get title =>
      _inter('title', 22, FontWeight.bold, AppColors.textPrimary);

  static TextStyle get heading =>
      _inter('heading', 20, FontWeight.w600, AppColors.textPrimary);

  static TextStyle get body =>
      _inter('body', 16, FontWeight.normal, AppColors.textPrimary);

  static TextStyle get bodyBold =>
      _inter('bodyBold', 16, FontWeight.w600, AppColors.textPrimary);

  static TextStyle get small =>
      _inter('small', 13, FontWeight.normal, AppColors.textSecondary);

  static TextStyle get label =>
      _inter('label', 14, FontWeight.w600, AppColors.textSecondary);

  /// Big totals, e.g. the balance at the top of a screen.
  static TextStyle get amountLarge => _inter(
    'amountLarge',
    28,
    FontWeight.bold,
    AppColors.textPrimary,
    tabular: true,
  );

  /// Amounts in lists. Add a colour with
  /// `.copyWith(color: AppColors.gave)` or `AppColors.got`.
  static TextStyle get amount => _inter(
    'amount',
    16,
    FontWeight.bold,
    AppColors.textPrimary,
    tabular: true,
  );
}
