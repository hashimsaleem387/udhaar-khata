import 'package:flutter/material.dart';

import '../services/privacy_controller.dart';
import 'masked_amount.dart';

/// Finds amounts like "Rs 12,400" or "Rs 12.50" inside a sentence.
final RegExp _money = RegExp(r'Rs -?[0-9][0-9,]*(\.[0-9]+)?');

/// A sentence cut into pieces, each marked "is it an amount?":
///   "Owes Rs 500 since May" -> [("Owes ", no), ("Rs 500", yes),
///   (" since May", no)]
List<({String text, bool isMoney})> splitMoney(String text) {
  final List<({String text, bool isMoney})> parts = [];
  int start = 0;
  for (final RegExpMatch m in _money.allMatches(text)) {
    if (m.start > start) {
      parts.add((text: text.substring(start, m.start), isMoney: false));
    }
    parts.add((text: m.group(0)!, isMoney: true));
    start = m.end;
  }
  if (start < text.length) {
    parts.add((text: text.substring(start), isMoney: false));
  }
  return parts;
}

/// A sentence that contains amounts ("5 customers crossed 30 days
/// (Rs 23,400)"). While amounts are hidden, each amount in it is a
/// blurred pill like MaskedAmount; the rest of the words always show.
/// Tap it to see the amounts for 3 seconds.
class MaskedText extends StatefulWidget {
  final String text;
  final String id;
  final TextStyle? style;
  final int? maxLines;

  /// Only tests pass their own controller.
  final PrivacyController? controller;

  const MaskedText(
    this.text, {
    super.key,
    required this.id,
    this.style,
    this.maxLines,
    this.controller,
  });

  @override
  State<MaskedText> createState() => _MaskedTextState();
}

class _MaskedTextState extends State<MaskedText> with PeekMixin {
  @override
  PrivacyController get privacy =>
      widget.controller ?? PrivacyController.instance;

  @override
  Widget build(BuildContext context) {
    final List<({String text, bool isMoney})> parts = splitMoney(widget.text);
    final bool hasMoney = parts.any((p) => p.isMoney);
    final bool shown = !hasMoney || privacy.isRevealed(widget.id) || peeking;
    final TextStyle style = DefaultTextStyle.of(
      context,
    ).style.merge(widget.style);
    final TextOverflow? overflow = widget.maxLines == null
        ? null
        : TextOverflow.ellipsis;

    final Widget content = shown
        ? Text(
            widget.text,
            style: style,
            maxLines: widget.maxLines,
            overflow: overflow,
          )
        : Text.rich(
            TextSpan(
              children: [
                for (final p in parts)
                  if (p.isMoney)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: HiddenAmountPill(style: style),
                    )
                  else
                    TextSpan(text: p.text),
              ],
            ),
            style: style,
            maxLines: widget.maxLines,
            overflow: overflow,
          );
    return withPeek(shown: shown, child: content);
  }
}
