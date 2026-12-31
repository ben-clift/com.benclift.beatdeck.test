import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sidedeck/state/dj_controller.dart';

const _amber = Color(0xFFFFB03A), _teal = Color(0xFF2EC4B6), _hot = Color(0xFFF2483A);
const _silver = Color(0xFFC9CCD2), _dim = Color(0xFF7D8088);

/// BeatDeck's own effects rack: lit pads in four families, a depth dial, the
/// beat length and a filter sweep. Drawn at 920 x 400 or wider.
class FxLabView extends StatefulWidget {
  const FxLabView({super.key, required this.dj});

  final DjController dj;

  /// The pad families: name, colour and the effect numbers (see fxNames).
  static const families = <(String, Color, List<int>)>[
    ('SPACE', _teal, [0, 1, 10, 11]),
    ('MOTION', Color(0xFF8FA8E8), [2, 3, 5, 6]),
    ('TONE', _amber, [8, 4, 13, 14]),
    ('CUT', _hot, [7, 12, 9]),
  ];

  @override
  State<FxLabView> createState() => _FxLabViewState();
}

class _FxLabViewState extends State<FxLabView> {
  static const _beats = [(0.125, '1/8'), (0.25, '1/4'), (0.5, '1/2'), (1.0, '1'), (2.0, '2'), (4.0, '4')];
  final Map<int, (bool, DateTime)> _down = {};

  @override
  Widget build(BuildContext context) {
    final dj = widget.dj;
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF8E9199), width: 2),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF303134), Color(0xFF18181A)]),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final f in FxLabView.families)
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(f.$1,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 3, color: f.$2)),
                      ),
                      for (var i = 0; i < 4; i++) Expanded(child: i < f.$3.length ? _pad(f.$3[i], f.$2) : const SizedBox.shrink()),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            _filterSweep(),
          ]),
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: 230,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0B0B0C),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFF4A4C52)),
            ),
            child: Column(children: [
              const Text('DEPTH', style: TextStyle(fontSize: 11, letterSpacing: 3, color: _silver, fontWeight: FontWeight.w800)),
              Expanded(child: _dial()),
              const Text('LENGTH IN BEATS', style: TextStyle(fontSize: 10, letterSpacing: 2, color: _dim)),
              const SizedBox(height: 6),
              for (var row = 0; row < 2; row++)
                Row(children: [for (final b in _beats.skip(row * 3).take(3)) Expanded(child: _key(b.$2, (dj.fxBeats - b.$1).abs() < 0.01, _teal, () => dj.setFx(beats: b.$1)))]),
              const SizedBox(height: 6),
              // Picks effects for each mix by itself; your own pads come first.
              Text('AUTO DJ FX  ${dj.autoFxLevel == 0 ? 'OFF' : dj.autoFxLevel}',
                  style: const TextStyle(fontSize: 11, letterSpacing: 2, color: _amber, fontWeight: FontWeight.w800)),
              SizedBox(
                height: 30,
                child: Slider(
                  value: dj.autoFxLevel.toDouble(),
                  max: 10,
                  divisions: 10,
                  activeColor: _amber,
                  onChanged: (v) => dj.setAutoFxLevel(v.round()),
                ),
              ),
              _key('ALL OFF', false, _hot, dj.fxLabClear),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _key(String label, bool on, Color colour, VoidCallback tap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: Container(
        margin: const EdgeInsets.all(2),
        height: 30,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? colour : const Color(0xFF1E1F22),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: on ? colour : const Color(0xFF4A4C52)),
        ),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: on ? Colors.black : _silver)),
      ),
    );
  }

  /// Tap to latch an effect on or off; hold to have it only while held. The
  /// brake is only ever held.
  Widget _pad(int fx, Color colour) {
    final dj = widget.dj;
    final mine = dj.fxLabOn(fx);
    final auto = !mine && dj.fxAutoOn(fx);
    final on = mine || auto;
    final holdOnly = DjController.fxNames[fx] == 'BRAKE';
    void release({bool cancelled = false}) {
      final d = _down.remove(fx);
      if (d == null) return;
      final tap = !cancelled && !holdOnly && DateTime.now().difference(d.$2).inMilliseconds < 300;
      dj.fxLabSet(fx, tap ? !d.$1 : (cancelled ? d.$1 : false));
    }

    return Listener(
      onPointerDown: (_) {
        _down[fx] = (mine, DateTime.now());
        dj.fxLabSet(fx, true);
      },
      onPointerUp: (_) => release(),
      onPointerCancel: (_) => release(cancelled: true),
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: on ? [colour, Color.lerp(colour, Colors.black, 0.3)!] : const [Color(0xFF2A2B2F), Color(0xFF151619)],
          ),
          border: Border.all(color: on ? Colors.white70 : const Color(0xFF4A4C52)),
          boxShadow: [if (on) BoxShadow(color: colour.withValues(alpha: 0.55), blurRadius: 14)],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(width: 26, height: 3, color: on ? Colors.black54 : colour),
          const SizedBox(height: 6),
          Text(DjController.fxNames[fx],
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: on ? Colors.black : _silver)),
          if (auto) const Text('AUTO', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 2, color: Colors.black87)),
        ]),
      ),
    );
  }

  Widget _dial() {
    final dj = widget.dj;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => dj.setFx(amount: dj.fxAmount - d.delta.dy / 160),
      onDoubleTap: () => dj.setFx(amount: 0.5),
      child: CustomPaint(
        size: Size.infinite,
        painter: _DialPainter(dj.fxAmount),
        child: Center(
          child: Text('${(dj.fxAmount * 100).round()}%', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _silver)),
        ),
      ),
    );
  }

  Widget _filterSweep() {
    final dj = widget.dj;
    // Your own setting, else wherever the mix has moved the filter.
    final v = dj.fxLabFilter != 0 ? dj.fxLabFilter : dj.autoFilter.clamp(-1.0, 1.0).toDouble();
    return Row(children: [
      const Text('LOW PASS', style: TextStyle(fontSize: 10, letterSpacing: 2, color: _teal)),
      Expanded(
        child: GestureDetector(
          onDoubleTap: () => dj.fxLabSetFilter(0),
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6,
              activeTrackColor: const Color(0xFF3A3C41),
              inactiveTrackColor: const Color(0xFF3A3C41),
              thumbColor: v == 0 ? _silver : (v < 0 ? _teal : _amber),
              overlayColor: Colors.transparent,
            ),
            child: Slider(value: v, min: -1, max: 1, onChanged: (x) => dj.fxLabSetFilter(x.abs() < 0.06 ? 0 : x)),
          ),
        ),
      ),
      const Text('HIGH PASS', style: TextStyle(fontSize: 10, letterSpacing: 2, color: _amber)),
    ]);
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 - 8;
    if (r <= 0) return;
    const start = math.pi * 0.75, sweep = math.pi * 1.5;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, sweep, false, ring..color = const Color(0xFF26282C));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, sweep * value, false, ring..color = _teal);
    canvas.drawCircle(
        c,
        r - 12,
        Paint()
          ..shader = const RadialGradient(colors: [Color(0xFF3A3C41), Color(0xFF17181B)]).createShader(Rect.fromCircle(center: c, radius: r - 12)));
    final a = start + sweep * value;
    final dir = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(c + dir * (r - 30), c + dir * (r - 16), Paint()
      ..color = _amber
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.value != value;
}
