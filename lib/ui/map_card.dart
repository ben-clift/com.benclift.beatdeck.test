import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sidedeck/theme/sidedeck_theme.dart';
import 'package:sidedeck/theme/theme_settings.dart';

/// The front page's way into the artist map: a small map drawn behind its
/// name, drifting gently.
class ArtistMapCard extends StatefulWidget {
  const ArtistMapCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<ArtistMapCard> createState() => _ArtistMapCardState();
}

class _ArtistMapCardState extends State<ArtistMapCard> with SingleTickerProviderStateMixin {
  late final _drift = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    final round = BorderRadius.circular(18);
    return Semantics(
      button: true,
      label: 'Artist map',
      child: Container(
        height: 128,
        decoration: BoxDecoration(
          borderRadius: round,
          border: Border.all(color: t.accentA.withValues(alpha: .55)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(t.panel, t.accentA, .28)!, t.panel, Color.lerp(t.panel, Colors.black, .35)!],
          ),
          boxShadow: [BoxShadow(color: t.accentA.withValues(alpha: .25), blurRadius: 22, offset: const Offset(0, 6))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: round,
            onTap: widget.onTap,
            child: ClipRRect(
              borderRadius: round,
              child: Stack(fit: StackFit.expand, children: [
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _drift,
                    builder: (_, __) => CustomPaint(painter: _Nodes(_drift.value, t.accentA, t.accentB)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('ARTIST MAP',
                            style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 28, letterSpacing: 2.4, color: t.text)),
                        const SizedBox(height: 2),
                        Text('Who sounds like who.\nHear them, get them, build a set.', style: TextStyle(fontSize: 13, height: 1.3, color: t.muted)),
                      ]),
                    ),
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: t.accentA),
                      child: Icon(Icons.arrow_forward, color: t.accentA.computeLuminance() > 0.35 ? Colors.black : Colors.white),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dots joined to a middle one, on the right of the card.
class _Nodes extends CustomPainter {
  _Nodes(this.turn, this.line, this.dot);

  final double turn;
  final Color line, dot;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width * .72, size.height * .5);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = line.withValues(alpha: .12);
    for (final r in const [30.0, 58.0, 90.0]) {
      canvas.drawCircle(centre, r, ring);
    }
    for (var i = 0; i < 9; i++) {
      // Each dot sways a little on its own beat.
      final angle = i * 2 * math.pi / 9 + math.sin(turn * 2 * math.pi + i) * .12;
      final far = 34.0 + (i * 37 % 60);
      final p = centre + Offset(math.cos(angle) * far * 1.25, math.sin(angle) * far * .65);
      canvas.drawLine(centre, p, Paint()..color = line.withValues(alpha: .28));
      canvas.drawCircle(p, 2.5 + i % 3, Paint()..color = dot.withValues(alpha: .55));
    }
    canvas.drawCircle(centre, 12, Paint()..color = line.withValues(alpha: .18));
    canvas.drawCircle(centre, 6, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_Nodes old) => old.turn != turn || old.line != line || old.dot != dot;
}
