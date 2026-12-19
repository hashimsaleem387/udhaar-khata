import 'package:flutter/material.dart';

import '../services/privacy_controller.dart';
import 'masked_amount.dart';

/// Finds amounts like "Rs 12,400" or "Rs 12.50" inside a sentence.
final RegExp _money = RegExp(r'Rs -?[0-9][0-9,]*(\.[0-9]+)?');

/// The sentence with every amount swapped for "Rs ••••••".
String hideMoneyIn(String text) =>
    text.replaceAll(_money, MaskedAmount.hiddenText);

/// A sentence that contains amounts ("5 customers crossed 30 days
/// (Rs 23,400)"). The amounts follow the eye with the same `id`, like
/// MaskedAmount; the rest of the words always show.
class MaskedText extends StatelessWidget {
  final String text;
  final String id;
  final TextStyle? style;
  final int? maxLines;

  const MaskedText(
    this.text, {
    super.key,
    required this.id,
    this.style,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final PrivacyController privacy = PrivacyController.instance;
    return ListenableBuilder(
      listenable: privacy,
      builder: (context, _) => Text(
        privacy.isRevealed(id) ? text : hideMoneyIn(text),
        style: style,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      ),
    );
  }
}
