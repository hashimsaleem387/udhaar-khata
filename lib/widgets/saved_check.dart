import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Shows a big green tick in the middle of the screen for a moment,
/// so it is obvious that something was saved:
///
///      ( ✓ )   pops in, holds, fades out (about 0.9 seconds)
///
/// It sits on top of everything (so it stays while the screen closes),
/// and taps go straight through it.
void showSavedCheck(BuildContext context, {Color? color}) {
  final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _SavedCheck(
      color: color ?? AppColors.got,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _SavedCheck extends StatefulWidget {
  final Color color;
  final VoidCallback onDone;

  const _SavedCheck({required this.color, required this.onDone});

  @override
  State<_SavedCheck> createState() => _SavedCheckState();
}

class _SavedCheckState extends State<_SavedCheck>
    with SingleTickerProviderStateMixin {
  /// 0 -> 1 over the whole show. The parts below use slices of it.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// Pops in (first 35%).
  late final Animation<double> _scale = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.35, curve: Curves.easeOutBack),
  );

  /// The tick draws itself (15% to 50%).
  late final Animation<double> _tick = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.15, 0.5, curve: Curves.easeOut),
  );

  /// Fades out (last 30%).
  late final Animation<double> _fade = Tween<double>(begin: 1, end: 0).animate(
    CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.7, 1, curve: Curves.easeIn),
    ),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Semantics(
          label: 'Saved',
          liveRegion: true,
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: _scale,
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x40000000),
                      blurRadius: 20,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: AnimatedBuilder(
                  animation: _tick,
                  builder: (context, _) =>
                      CustomPaint(painter: _TickPainter(progress: _tick.value)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a white tick, [progress] 0 = nothing, 1 = the full tick.
class _TickPainter extends CustomPainter {
  final double progress;

  const _TickPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final Path tick = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.67)
      ..lineTo(size.width * 0.73, size.height * 0.36);
    final Paint paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.09
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Draw only the first part of the line, so it "writes" itself.
    for (final metric in tick.computeMetrics()) {
      canvas.drawPath(
        metric.extractPath(0, metric.length * progress.clamp(0, 1)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.progress != progress;
}
