import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/privacy_controller.dart';

/// THE eye, in the app bar of every screen that shows amounts. One tap
/// shows every amount in the app; another tap hides them all again.
/// (They also hide by themselves after the "Hide again after" time.)
///
/// Not shown when the "Hide amounts" setting is off.
class PrivacyEyeButton extends StatelessWidget {
  /// Only tests pass their own controller.
  final PrivacyController? controller;

  const PrivacyEyeButton({super.key, this.controller});

  @override
  Widget build(BuildContext context) {
    final PrivacyController privacy = controller ?? PrivacyController.instance;
    return ListenableBuilder(
      listenable: privacy,
      builder: (context, _) {
        if (!privacy.enabled) return const SizedBox.shrink();
        final bool showing = privacy.allRevealed;
        return IconButton(
          // A short cross-fade between the open and closed eye.
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Icon(
              showing ? Icons.visibility_off : Icons.visibility,
              key: ValueKey<bool>(showing),
            ),
          ),
          tooltip: showing ? 'Hide all amounts' : 'Show all amounts',
          onPressed: () {
            HapticFeedback.selectionClick();
            privacy.toggleAll();
          },
        );
      },
    );
  }
}
