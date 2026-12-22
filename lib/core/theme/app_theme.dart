import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'app_spacing.dart';

/// The app-wide look. Plugged into `MaterialApp(theme: ...)`, so every
/// AppBar, Card, TextField and button gets these defaults without the
/// screen having to style it. There is a light and a dark version.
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

  /// The light look. (Also switches AppColors to light.)
  static ThemeData get light => forDark(false);

  /// The dark look. (Also switches AppColors to dark.)
  static ThemeData get dark => forDark(true);

  /// The look for light (false) or dark (true). AppColors is switched to
  /// match, so screens that use AppColors directly follow it too.
  static ThemeData forDark(bool dark) {
    AppColors.setDark(dark);
    final ColorScheme colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF00695C),
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: AppColors.primary,
      onPrimary: AppColors.onPrimary,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      error: AppColors.gave,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      // Inter everywhere, even for widgets that don't use AppTextStyles.
      textTheme:
          GoogleFonts.interTextTheme(
            dark ? ThemeData.dark().textTheme : ThemeData.light().textTheme,
          ).apply(
            bodyColor: AppColors.textPrimary,
            displayColor: AppColors.textPrimary,
          ),
      // Every tappable thing is at least 48 x 48 px (easy to hit with a thumb).
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      // A short, calm slide-up between screens on every phone.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.appBar,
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
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(AppSpacing.radiusMd),
          ),
          // A hairline edge in dark mode, where shadows don't show.
          side: dark ? BorderSide(color: AppColors.border) : BorderSide.none,
        ),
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
            foregroundColor: AppColors.onPrimary,
            elevation: 0,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: _mainButtonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(_minTapTarget, _minTapTarget),
          shape: _roundedMd,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(_minTapTarget, _minTapTarget),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        shape: const StadiumBorder(),
      ),
      // Floating snackbars sit above the bottom buttons, with rounded
      // corners; "Undo" stands out.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: _roundedMd,
        actionTextColor: dark ? AppColors.primary : const Color(0xFF80CBC4),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusLg),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppSpacing.radiusLg)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primaryLight,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppColors.primary
                : AppColors.textSecondary,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: AppColors.divider,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
