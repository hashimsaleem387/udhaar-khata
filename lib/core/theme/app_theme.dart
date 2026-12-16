import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'app_spacing.dart';

/// The app-wide look. Plugged into `MaterialApp(theme: AppTheme.light)`,
/// so every AppBar, Card, TextField and button gets these defaults
/// without the screen having to style it.
class AppTheme {
  AppTheme._();

  static const double _buttonHeight = 56;
  static const double _minTapTarget = 48;

  static const RoundedRectangleBorder _roundedMd = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(AppSpacing.radiusMd)),
  );

  static OutlineInputBorder _inputBorder(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: const BorderRadius.all(
        Radius.circular(AppSpacing.radiusMd),
      ),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  /// Shared by ElevatedButton and FilledButton: 56 px tall,
  /// radius 12, text 17 w600.
  static ButtonStyle get _mainButtonStyle => ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(_minTapTarget, _buttonHeight),
        ),
        shape: const WidgetStatePropertyAll(_roundedMd),
        textStyle: WidgetStatePropertyAll(
          GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      );

  static ThemeData get light {
    final ColorScheme colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      error: AppColors.gave,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,

      // Inter everywhere, even for widgets that don't use AppTextStyles.
      textTheme: GoogleFonts.interTextTheme().apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),

      // Every tappable thing is at least 48 x 48 px (easy to hit with a thumb).
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,

      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: GoogleFonts.inter(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),

      cardTheme: const CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: _roundedMd,
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.all(AppSpacing.md),
        border: _inputBorder(AppColors.border),
        enabledBorder: _inputBorder(AppColors.border),
        focusedBorder: _inputBorder(AppColors.primary, width: 2),
        errorBorder: _inputBorder(AppColors.gave),
        focusedErrorBorder: _inputBorder(AppColors.gave, width: 2),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _mainButtonStyle.merge(
          ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(style: _mainButtonStyle),

      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),

      dividerTheme: const DividerThemeData(
        color: AppColors.divider,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
