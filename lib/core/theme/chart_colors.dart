import 'package:flutter/material.dart';

/// Colours for the Analytics charts. Checked for colour-blind readers:
/// red/green can't be told apart by many people, so "collected" is blue.
class ChartColors {
  ChartColors._();

  /// Udhaar given (the app's "gave" red).
  static const Color given = Color(0xFFC62828);

  /// Money collected.
  static const Color collected = Color(0xFF2370CD);

  /// Aging buckets, light (new) to dark (old): one blue, getting darker.
  static const List<Color> aging = [
    Color(0xFF84B9F3),
    Color(0xFF338CED),
    Color(0xFF2370CD),
    Color(0xFF1757AC),
    Color(0xFF0E3D7E),
  ];
}
