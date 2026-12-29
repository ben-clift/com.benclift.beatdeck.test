import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/set_flow.dart';
import 'package:sidedeck/automix/set_order.dart';

void main() {
  const styles = ['House', 'Techno', 'Hard techno', 'Burning Man house', 'Drum & bass'];

  test('a spoken request gives length, style and shape', () {
    final r = SetRequest.parse('make me a 1hr burning man set', styles);
    expect((r.minutes, r.style, r.arc), (60, 'Burning Man house', FlowArc.journey));
    final r2 = SetRequest.parse('1 hour 30 mins of hard techno, peak time', styles);
    expect((r2.minutes, r2.style, r2.arc), (90, 'Hard techno', FlowArc.peak));
    final r3 = SetRequest.parse('45 min dnb warm up', styles);
    expect((r3.minutes, r3.style, r3.arc), (45, 'Drum & bass', FlowArc.warmup));
    expect(SetRequest.parse('something nice', styles).style, isNull);
  });

  test('a building set rises in tempo and fills the time', () {
    final pool = [for (var i = 0; i < 40; i++) (FlowTrack('t$i', bpm: 112 + i * 0.45), 330000)];
    final set = orderSet(pool, 60, FlowArc.build, random: math.Random(1));
    expect(set.paths.length, 12);
    expect(set.paths.toSet().length, 12);
    double bpm(String p) => 112 + int.parse(p.substring(1)) * 0.45;
    double mean(Iterable<String> l) => l.map(bpm).reduce((a, b) => a + b) / l.length;
    expect(mean(set.paths.skip(8)), greaterThan(mean(set.paths.take(4)) + 4));
  });
}
