import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/money_format.dart';
import '../services/privacy_controller.dart';

/// An amount that can be hidden, like the Easypaisa balance:
/// "Rs ••••••" until you tap the eye, then "Rs 12,400" fades in.
///
/// Use it EVERYWHERE an amount is shown, so privacy works the same in the
/// whole app. Amounts with the same `id` show and hide together.
class MaskedAmount extends StatelessWidget {
  /// The amount in paisa.
  final int amountPaisa;

  /// Which group this amount belongs to, e.g. PrivacyController.totalId
  /// or PrivacyController.customerId(5).
  final String id;

  final TextStyle? style;

  /// Show the eye button next to the amount. Turn it off for extra
  /// amounts that follow another amount's eye (e.g. "Overdue: Rs X").
  final bool showEye;

  /// Text before the amount, e.g. "Overdue: ".
  final String prefix;

  /// Size of the eye icon.
  final double eyeSize;

  /// Only tests pass their own controller.
  final PrivacyController? controller;

  /// What a hidden amount looks like.
  static const String hiddenText = 'Rs ••••••';

  const MaskedAmount({
    super.key,
    required this.amountPaisa,
    required this.id,
    this.style,
    this.showEye = true,
    this.prefix = '',
    this.eyeSize = 20,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final PrivacyController privacy = controller ?? PrivacyController.instance;

    // ListenableBuilder redraws only this widget when privacy changes.
    return ListenableBuilder(
      listenable: privacy,
      builder: (context, _) {
        final bool revealed = privacy.isRevealed(id);

        // AnimatedSwitcher fades between the hidden and shown text.
        // The `key` tells it that the text really changed.
        final Widget amount = AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Text(
            '$prefix${revealed ? formatMoney(amountPaisa) : hiddenText}',
            key: ValueKey<bool>(revealed),
            style: style,
          ),
        );
        // An amount never breaks over two lines or runs off the screen:
        // when there is not enough room (small phone, big text) it
        // shrinks a little instead.
        if (!showEye || !privacy.enabled) return _shrinkToFit(amount);

        return _shrinkToFit(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              amount,
              IconButton(
                onPressed: () => privacy.toggle(id),
                icon: Icon(
                  revealed ? Icons.visibility_off_outlined : Icons.visibility,
                ),
                iconSize: eyeSize,
                color: AppColors.textSecondary,
                tooltip: revealed ? 'Hide amount' : 'Show amount',
                // A smaller button so rows stay compact.
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        );
      },
    );
  }

  /// Full size when it fits; smaller (never bigger) when it doesn't.
  static Widget _shrinkToFit(Widget child) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        // Start-aligned like plain text, if given more room than needed.
        alignment: AlignmentDirectional.centerStart,
        child: child,
      );
}
