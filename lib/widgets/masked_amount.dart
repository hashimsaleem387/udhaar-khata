import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/money_format.dart';
import '../services/privacy_controller.dart';

/// An amount that can be hidden.
///
/// Hidden, it is a soft blurred pill with a PRETEND "Rs 88,888" inside,
/// in the amount's own colour (red stays red, green stays green), so you
/// still see "owes" or "paid" at a glance, but not how much, nor even
/// how many digits.
///
/// - The eye in the app bar shows every amount at once.
/// - Tapping one hidden amount shows just that one for 3 seconds.
///
/// Use it EVERYWHERE an amount is shown, so privacy works the same in
/// the whole app.
class MaskedAmount extends StatefulWidget {
  /// The amount in paisa.
  final int amountPaisa;

  /// Which part of the app this amount belongs to, e.g.
  /// PrivacyController.totalId or PrivacyController.customerId(5).
  final String id;

  final TextStyle? style;

  /// Text before the amount, e.g. "Overdue: ". It always shows.
  final String prefix;

  /// Only tests pass their own controller.
  final PrivacyController? controller;

  /// Roll the number up from 0 when it appears (and to the new value
  /// when it changes). For the big totals only.
  final bool countUp;

  /// The pretend amount shown (blurred) while hidden.
  static const String fakeAmount = 'Rs 88,888';

  /// How long the count-up takes.
  static const Duration countUpTime = Duration(milliseconds: 350);

  const MaskedAmount({
    super.key,
    required this.amountPaisa,
    required this.id,
    this.style,
    this.prefix = '',
    this.controller,
    this.countUp = false,
  });

  @override
  State<MaskedAmount> createState() => _MaskedAmountState();
}

class _MaskedAmountState extends State<MaskedAmount> with PeekMixin {
  @override
  PrivacyController get privacy =>
      widget.controller ?? PrivacyController.instance;

  @override
  Widget build(BuildContext context) {
    final bool shown = privacy.isRevealed(widget.id) || peeking;
    final TextStyle style = DefaultTextStyle.of(
      context,
    ).style.merge(widget.style);

    Text amountText(int paisa) =>
        Text('${widget.prefix}${formatMoney(paisa)}', style: style);

    final Widget content = shown
        ? widget.countUp
              ? TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: widget.amountPaisa.toDouble()),
                  // Starts from 0 each time it appears (it is a new
                  // widget then), and glides to a new total after that.
                  duration: MaskedAmount.countUpTime,
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => amountText(
                    value == widget.amountPaisa
                        ? widget.amountPaisa
                        // Whole rupees while rolling (no flicker of paisa).
                        : (value / paisaPerRupee).round() * paisaPerRupee,
                  ),
                )
              : amountText(widget.amountPaisa)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.prefix.isNotEmpty) Text(widget.prefix, style: style),
              HiddenAmountPill(style: style),
            ],
          );

    return withPeek(
      shown: shown,
      // An amount never breaks over two lines or runs off the screen:
      // when there is not enough room (small phone, big text) it shrinks
      // a little instead.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        // Start-aligned like plain text, if given more room than needed.
        alignment: AlignmentDirectional.centerStart,
        child: content,
      ),
    );
  }
}

/// The hidden look: a rounded pill with a blurred "Rs 88,888" in the
/// amount's colour.
class HiddenAmountPill extends StatelessWidget {
  final TextStyle style;

  const HiddenAmountPill({super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    final Color color = style.color ?? AppColors.textPrimary;
    final double size = style.fontSize ?? 14;
    return Semantics(
      label: 'Amount hidden. Tap to show.',
      child: ExcludeSemantics(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: size * 0.35),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(size),
          ),
          // The blur grows with the text, so big and small amounts look
          // equally unreadable.
          child: _DrawnOnce(
            // A new look needs a new picture.
            key: ValueKey((style, MediaQuery.textScalerOf(context))),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: size * 0.28,
                sigmaY: size * 0.28,
                tileMode: TileMode.decal,
              ),
              child: Text(MaskedAmount.fakeAmount, style: style),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws [child] once and then shows that picture. A blur is slow to draw,
/// and a list full of them made scrolling stutter on simple phones.
class _DrawnOnce extends StatefulWidget {
  final Widget child;

  const _DrawnOnce({super.key, required this.child});

  @override
  State<_DrawnOnce> createState() => _DrawnOnceState();
}

class _DrawnOnceState extends State<_DrawnOnce> {
  final SnapshotController _picture = SnapshotController(
    allowSnapshotting: true,
  );

  @override
  void dispose() {
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _picture,
    mode: SnapshotMode.permissive,
    child: widget.child,
  );
}

/// The shared "tap a hidden amount to peek" behaviour, used by
/// MaskedAmount and MaskedText.
mixin PeekMixin<T extends StatefulWidget> on State<T> {
  /// The controller to follow.
  PrivacyController get privacy;

  /// True for the 3 seconds after a tap.
  bool peeking = false;
  Timer? _peekTimer;
  late PrivacyController _listening;
  late int _hideCount;

  @override
  void initState() {
    super.initState();
    _listening = privacy;
    _hideCount = _listening.hideCount;
    _listening.addListener(_onPrivacyChanged);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Tests may swap the controller.
    if (!identical(privacy, _listening)) {
      _listening.removeListener(_onPrivacyChanged);
      _listening = privacy;
      _hideCount = _listening.hideCount;
      _listening.addListener(_onPrivacyChanged);
    }
  }

  @override
  void dispose() {
    _peekTimer?.cancel();
    _listening.removeListener(_onPrivacyChanged);
    super.dispose();
  }

  void _onPrivacyChanged() {
    if (!mounted) return;
    // "Hide all" (or the app going to the background) ends a peek too.
    if (_listening.hideCount != _hideCount) {
      _hideCount = _listening.hideCount;
      _stopPeek();
    }
    setState(() {});
  }

  Future<void> _peek() async {
    if (!await privacy.allowPeek() || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() => peeking = true);
    _peekTimer?.cancel();
    _peekTimer = Timer(PrivacyController.peekTime, () {
      if (mounted) setState(_stopPeek);
    });
  }

  void _stopPeek() {
    _peekTimer?.cancel();
    _peekTimer = null;
    peeking = false;
  }

  /// Fades between hidden and shown, and makes a hidden amount
  /// tappable. A shown amount lets taps through to the row under it.
  Widget withPeek({required bool shown, required Widget child}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: shown ? null : _peek,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [...previous, ?current],
        ),
        child: KeyedSubtree(key: ValueKey<bool>(shown), child: child),
      ),
    );
  }
}
