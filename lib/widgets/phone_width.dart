import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Keeps the app at a comfortable phone width on a wide screen (a laptop
/// or tablet browser): the app sits in a [maxWidth] column in the middle,
/// instead of stretching names and amounts far apart.
///
/// On a phone (narrower than [maxWidth]) it changes nothing.
class PhoneWidth extends StatelessWidget {
  final Widget child;

  /// The widest the app gets.
  static const double maxWidth = 600;

  const PhoneWidth({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    if (media.size.width <= maxWidth) return child;
    return ColoredBox(
      // The empty sides: a shade darker than the app's background.
      color: AppColors.isDark
          ? const Color(0xFF080B0C)
          : const Color(0xFFE3E8EB),
      child: Center(
        child: Container(
          // + 2: room for the two 1 px side lines, so the app gets
          // exactly maxWidth.
          width: maxWidth + 2,
          decoration: BoxDecoration(
            border: Border.symmetric(
              vertical: BorderSide(color: AppColors.border),
            ),
          ),
          child: ClipRect(
            // Screens, sheets and dialogs all see the narrower width.
            child: MediaQuery(
              data: media.copyWith(size: Size(maxWidth, media.size.height)),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
