import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sidedeck/theme/theme_settings.dart';

/// The way in: one big round button, with a ring of bars moving round it and
/// pulses rolling outwards. Tapping it bursts, then [onEnter] runs.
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
      final button = size * 0.52;
      return Center(
        child: SizedBox(
          width: size,
          height: size,
          child: AnimatedBuilder(
            animation: Listenable.merge([_loop, _burst]),
            builder: (context, _) {
              final burst = Curves.easeIn.transform(_burst.value);
              // Two soft beats a second, like a slow kick drum.
              final beat = math.pow(1 - (_loop.value * 8) % 1, 3).toDouble();
              return Opacity(
                opacity: 1 - burst,
                child: Transform.scale(
                  scale: 1 + burst * 0.9,
                  child: CustomPaint(
                    painter: _Rings(_loop.value, button / 2, t.accentA, t.accentB),
                    child: Center(
                      child: Semantics(
                        button: true,
                        label: 'Enter BeatDeck',
                        child: GestureDetector(
                          onTap: _enter,
                          child: Container(
                            width: button * (1 + 0.035 * beat),
                            height: button * (1 + 0.035 * beat),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: SweepGradient(
                                transform: GradientRotation(_loop.value * 2 * math.pi),
                                colors: [t.accentA, t.accentB, t.accentA],
                              ),
                              boxShadow: [BoxShadow(color: t.accentA.withValues(alpha: 0.35 + 0.35 * beat), blurRadius: 30 + 26 * beat, spreadRadius: 2)],
                            ),
                            child: Container(
                              margin: const EdgeInsets.all(7),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: t.bg),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Icon(Icons.play_arrow_rounded, size: button * 0.38, color: t.accentA),
                                Text('ENTER', style: TextStyle(fontSize: button * 0.11, fontWeight: FontWeight.w800, letterSpacing: 6, color: t.text)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    });
  }
}

class _Rings extends CustomPainter {
  _Rings(this.t, this.radius, this.a, this.b);

  final double t, radius;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final edge = size.shortestSide / 2;
    // Pulses rolling out from the button.
    for (var i = 0; i < 3; i++) {
      final p = (t * 2 + i / 3) % 1;
      canvas.drawCircle(
        centre,
        radius + (edge - radius) * p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = a.withValues(alpha: 0.4 * (1 - p)),
      );
    }
    // A ring of level bars.
    const bars = 64;
    for (var i = 0; i < bars; i++) {
      final angle = i / bars * 2 * math.pi;
      final level = 0.5 + 0.5 * math.sin(angle * 5 + t * 6 * math.pi) * math.sin(angle * 3 - t * 4 * math.pi);
      final from = radius + 14;
      final to = from + 6 + (edge - radius) * 0.34 * level;
      final way = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        centre + way * from,
        centre + way * to,
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(a, b, level)!.withValues(alpha: 0.75),
      );
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.t != t || old.a != a || old.b != b || old.radius != radius;
}
