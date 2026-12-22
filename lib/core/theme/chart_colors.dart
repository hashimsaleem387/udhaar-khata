import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Colours for the Analytics charts. Checked for colour-blind readers:
/// red/green can't be told apart by many people, so "collected" is blue.
/// In the dark look the colours are lighter, so they show on the dark
/// cards.
class ChartColors {
  ChartColors._();

  /// Udhaar given (the app's "gave" red).
  static Color get given => AppColors.gave;

  /// Money collected.
  static Color get collected =>
      AppColors.isDark ? const Color(0xFF6AAAF2) : const Color(0xFF2370CD);

  /// Aging buckets, new to old: one blue, getting stronger.
  static List<Color> get aging => AppColors.isDark ? _agingDark : _agingLight;

  static const List<Color> _agingLight = [
    Color(0xFF84B9F3),
    Color(0xFF338CED),
    Color(0xFF2370CD),
    Color(0xFF1757AC),
    Color(0xFF0E3D7E),
  ];

  static const List<Color> _agingDark = [
    Color(0xFF2B5C93),
    Color(0xFF3A78C2),
    Color(0xFF5596E3),
    Color(0xFF84B9F3),
    Color(0xFFC2DCF9),
  ];
}
