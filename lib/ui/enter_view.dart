import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sidedeck/theme/theme_settings.dart';

/// The way in: a lotus flower that breathes open and closed, with ripples
/// rolling out from it. Tapping it bursts, then [onEnter] runs.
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
                      child: CustomPaint(painter: _Lotus(_loop.value, t.accentA, t.accentB)),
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

class _Lotus extends CustomPainter {
  _Lotus(this.t, this.a, this.b);

  final double t;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final edge = size.shortestSide / 2;
    // 0 closed to 1 open, one breath per loop.
    double breath(double delay) => 0.5 - 0.5 * math.cos((t - delay) * 2 * math.pi);

    // Ripples on the water.
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1;
      canvas.drawCircle(
        centre,
        edge * (0.4 + 0.6 * p),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = a.withValues(alpha: 0.3 * (1 - p)),
      );
    }

    // The glow under the flower.
    final glow = edge * (0.7 + 0.15 * breath(0));
    canvas.drawCircle(
      centre,
      glow,
      Paint()
        ..shader = RadialGradient(colors: [a.withValues(alpha: 0.35), a.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: centre, radius: glow)),
    );

    // Three rings of petals, outer first; each opens a little after the one
    // inside it. A turn of one petal per loop, so the loop has no jump.
    void ring(int petals, double length, double width, double delay, double offset, int turn, Color from, Color to) {
      final open = breath(delay);
      final reach = edge * length * (0.86 + 0.14 * open);
      final half = edge * width * (0.8 + 0.2 * open);
      final petal = Path()
        ..moveTo(0, 0)
        ..cubicTo(half * 1.1, -reach * 0.25, half, -reach * 0.72, 0, -reach)
        ..cubicTo(-half, -reach * 0.72, -half * 1.1, -reach * 0.25, 0, 0);
      final fill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [from.withValues(alpha: 0.2), to.withValues(alpha: 0.75)],
        ).createShader(Rect.fromLTRB(-half, -reach, half, 0));
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Color.lerp(to, Colors.white, 0.12)!.withValues(alpha: 0.8);
      for (var i = 0; i < petals; i++) {
        canvas.save();
        canvas.translate(centre.dx, centre.dy);
        canvas.rotate((i + offset + turn * t) * 2 * math.pi / petals);
        canvas.drawPath(petal, fill);
        canvas.drawPath(petal, line);
        canvas.restore();
      }
    }

    // Deep, dark petals in the theme's colours; the inner ring a touch lighter.
    Color deep(Color c, double black) => Color.lerp(c, Colors.black, black)!;
    ring(12, 0.86, 0.19, 0.16, 0, 1, deep(a, 0.8), deep(b, 0.55));
    ring(8, 0.66, 0.2, 0.08, 0.5, -1, deep(b, 0.75), deep(a, 0.45));
    ring(6, 0.44, 0.16, 0, 0, 1, deep(a, 0.7), deep(a, 0.25));

    // The heart of the flower.
    final heart = edge * (0.08 + 0.025 * breath(0));
    canvas.drawCircle(centre, heart * 1.7, Paint()..color = a.withValues(alpha: 0.35));
    canvas.drawCircle(centre, heart, Paint()..color = Color.lerp(a, Colors.black, 0.15)!);
  }

  @override
  bool shouldRepaint(_Lotus old) => old.t != t || old.a != a || old.b != b;
}
