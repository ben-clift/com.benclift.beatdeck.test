import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sidedeck/theme/theme_settings.dart';

/// The way in: a record turning, ringed by moving sound bars. Tapping it bursts, then [onEnter] runs.
class EnterView extends StatefulWidget {
  const EnterView({super.key, required this.onEnter});

  final VoidCallback onEnter;

  @override
  State<EnterView> createState() => _EnterViewState();
}

class _EnterViewState extends State<EnterView> with TickerProviderStateMixin {
  late final _loop = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  late final _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void dispose() {
    _loop.dispose();
    _burst.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    if (_burst.isAnimating || _burst.isCompleted) return;
    HapticFeedback.mediumImpact();
    await _burst.forward();
    if (mounted) widget.onEnter();
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    return LayoutBuilder(builder: (context, c) {
      final size = math.min(c.maxWidth, c.maxHeight);
      return Center(
        child: Semantics(
          button: true,
          label: 'Enter BeatDeck',
          child: GestureDetector(
            key: const Key('enter'),
            behavior: HitTestBehavior.opaque,
            onTap: _enter,
            child: SizedBox(
              width: size,
              height: size,
              child: AnimatedBuilder(
                animation: Listenable.merge([_loop, _burst]),
                builder: (context, _) {
                  final burst = Curves.easeIn.transform(_burst.value);
                  return Opacity(
                    opacity: 1 - burst,
                    child: Transform.scale(
                      scale: 1 + burst * 0.9,
                      child: CustomPaint(painter: _Record(_loop.value, t.accentA, t.accentB)),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// A dark record turning slowly, ringed by sound bars that move to a beat.
class _Record extends CustomPainter {
  _Record(this.t, this.a, this.b);

  final double t; // 0 to 1 round each loop
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final edge = size.shortestSide / 2;
    final turn = t * 2 * math.pi;
    // Eight beats a loop: a sharp hit that dies away.
    final beat = math.pow(1 - (t * 8) % 1, 3).toDouble();
    Color deep(Color c, double black) => Color.lerp(c, Colors.black, black)!;
    Paint line(Color c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = c;

    final glow = edge * (0.86 + 0.06 * beat);
    canvas.drawCircle(
      centre,
      glow,
      Paint()
        ..shader = RadialGradient(colors: [a.withValues(alpha: 0.3), a.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: centre, radius: glow)),
    );

    // The sound bars. Whole numbers of waves, so the loop has no jump.
    const bars = 72;
    for (var i = 0; i < bars; i++) {
      final x = i * 2 * math.pi / bars;
      final wave = (0.5 + 0.5 * math.sin(3 * x + 2 * turn)) * (0.5 + 0.5 * math.sin(7 * x - 3 * turn));
      final from = edge * 0.72;
      final to = from + edge * (0.03 + 0.17 * wave + 0.05 * beat);
      final way = Offset(math.cos(x), math.sin(x));
      canvas.drawLine(
        centre + way * from,
        centre + way * to,
        line(Color.lerp(a, b, 0.5 + 0.5 * math.sin(x + turn))!.withValues(alpha: 0.75), edge * 0.022)..strokeCap = StrokeCap.round,
      );
    }

    // The record.
    final disc = edge * 0.66;
    canvas.drawCircle(centre, disc, Paint()..color = const Color(0xFF0B0D10));
    canvas.drawCircle(centre, disc, line(a.withValues(alpha: 0.55), 2));
    for (var r = 0.42; r < 0.95; r += 0.045) {
      canvas.drawCircle(centre, disc * r, line(Colors.white.withValues(alpha: 0.07), 1));
    }
    // Light catching the grooves turns with it.
    canvas.drawCircle(
      centre,
      disc * 0.96,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(turn),
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.08, 0.18, 0.5, 0.58, 0.68, 1],
        ).createShader(Rect.fromCircle(center: centre, radius: disc)),
    );

    // The label in the middle, with a mark so the turning shows.
    final label = disc * 0.36;
    canvas.drawCircle(centre, label, Paint()..color = deep(a, 0.35));
    canvas.drawCircle(centre, label * 0.78, line(deep(b, 0.2), 2));
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(turn);
    // A play arrow: tap to go in.
    final p = label * 0.38;
    canvas.drawPath(
      Path()
        ..moveTo(p, 0)
        ..lineTo(-p * 0.6, -p * 0.85)
        ..lineTo(-p * 0.6, p * 0.85)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Record old) => old.t != t || old.a != a || old.b != b;
}
