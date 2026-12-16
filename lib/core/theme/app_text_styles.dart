import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Every text style used in the app, all in the Inter font.
///
/// These are `static final` (not `const`) because `GoogleFonts.inter(...)`
/// is a function call that runs when the app starts, so Dart cannot
/// treat it as a compile-time constant.
class AppTextStyles {
  AppTextStyles._();

  /// Makes every digit the same width, so amounts line up in a column.
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static final TextStyle title = GoogleFonts.inter(
    fontSize: 22,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );

  static final TextStyle heading = GoogleFonts.inter(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static final TextStyle body = GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.normal,
    color: AppColors.textPrimary,
  );

  static final TextStyle bodyBold = GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static final TextStyle small = GoogleFonts.inter(
    fontSize: 13,
    fontWeight: FontWeight.normal,
    color: AppColors.textSecondary,
  );

  static final TextStyle label = GoogleFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.textSecondary,
  );

  /// Big totals, e.g. the balance at the top of a screen.
  static final TextStyle amountLarge = GoogleFonts.inter(
    fontSize: 28,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
    fontFeatures: _tabular,
  );

  /// Amounts in lists. Add a colour with
  /// `.copyWith(color: AppColors.gave)` or `AppColors.got`.
  static final TextStyle amount = GoogleFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
    fontFeatures: _tabular,
  );
}
