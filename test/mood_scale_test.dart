import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/mood_scale.dart';

void main() {
  test('tempo climbs from sleep to epic', () {
    var last = 0.0;
    for (var v = 0; v <= 100; v += 5) {
      final (lo, hi) = MoodScale.tempo(v, 118, 128);
      expect(hi, greaterThan(lo), reason: '$v');
      expect((lo + hi) / 2, greaterThanOrEqualTo(last), reason: '$v');
      last = (lo + hi) / 2;
    }
    expect(MoodScale.tempo(50, 118, 128), (118.0, 128.0));
    expect(MoodScale.name(0), 'Sleep');
    expect(MoodScale.name(100), 'Epic');
  });
}
