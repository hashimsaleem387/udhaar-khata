import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:udhaar_khata/core/theme/app_colors.dart';
import 'package:udhaar_khata/core/theme/app_text_styles.dart';
import 'package:udhaar_khata/core/theme/app_theme.dart';
import 'package:udhaar_khata/models/app_settings.dart';

/// How readable text of colour `a` is on colour `b` (1 = invisible,
/// 21 = black on white). 4.5 or more is easy to read; 3 is the least
/// for big text and icons.
double contrast(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double hi = la > lb ? la : lb;
  final double lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  tearDown(() => AppColors.setDark(false));

  for (final bool dark in [false, true]) {
    group(dark ? 'dark look' : 'light look', () {
      setUp(() => AppColors.setDark(dark));

      test('normal text is easy to read on cards and the background', () {
        for (final Color bg in [AppColors.surface, AppColors.background]) {
          expect(contrast(AppColors.textPrimary, bg), greaterThan(7));
          expect(contrast(AppColors.textSecondary, bg), greaterThan(4.5));
        }
      });

      test('red and green amounts are readable', () {
        for (final Color money in [AppColors.gave, AppColors.got]) {
          expect(contrast(money, AppColors.surface), greaterThan(4.5));
        }
      });

      test('button text is readable on its button', () {
        expect(
          contrast(AppColors.onPrimary, AppColors.primary),
          greaterThan(4.5),
        );
        for (final Color money in [AppColors.gave, AppColors.got]) {
          expect(contrast(AppColors.onMoney, money), greaterThan(4.5));
        }
      });

      test('text on the teal hero card is readable', () {
        for (final Color bg in AppColors.heroGradient.colors) {
          expect(contrast(AppColors.onHero, bg), greaterThan(4.5));
          expect(contrast(AppColors.onHeroSoft, bg), greaterThan(3));
          expect(contrast(AppColors.gaveOnHero, bg), greaterThan(3));
          expect(contrast(AppColors.gotOnHero, bg), greaterThan(3));
        }
      });

      test('the theme matches the look', () {
        final ThemeData theme = AppTheme.forDark(dark);
        expect(theme.brightness, dark ? Brightness.dark : Brightness.light);
        expect(theme.scaffoldBackgroundColor, AppColors.background);
        // Text styles follow the look too.
        expect(AppTextStyles.body.color, AppColors.textPrimary);
      });
    });
  }

  test('switching the look changes the colours', () {
    AppColors.setDark(false);
    final Color light = AppColors.background;
    AppColors.setDark(true);
    expect(AppColors.background, isNot(light));
    expect(AppColors.isDark, isTrue);
  });

  group('Theme setting', () {
    test('defaults to the phone and is saved and read back', () {
      expect(const AppSettings().theme, ThemeChoice.phone);
      final AppSettings dark = const AppSettings().copyWith(
        theme: ThemeChoice.dark,
      );
      expect(AppSettings.fromMap(dark.toMap()).theme, ThemeChoice.dark);
    });

    test('a broken saved value falls back to the phone', () {
      expect(AppSettings.fromMap({'theme': 'purple'}).theme, ThemeChoice.phone);
    });
  });
}
