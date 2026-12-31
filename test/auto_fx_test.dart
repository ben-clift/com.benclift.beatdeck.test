import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/auto_fx.dart';
import 'package:sidedeck/automix/transition_style.dart';
import 'package:sidedeck/state/dj_controller.dart';

(int, double) move(TransitionKind kind, double t, {int level = 8, double bpm = 124, double seconds = 30, bool clash = false}) =>
    autoFxMove(level: level, kind: kind, bpm: bpm, seconds: seconds, clash: clash, t: t);

List<String> names(int mask) =>
    [for (var i = 0; i < DjController.fxNames.length; i++) if (mask & (1 << i) != 0) DjController.fxNames[i]];

void main() {
  test('each kind of mix gets its own effects', () {
    expect(names(move(TransitionKind.smooth, 0.3).$1), isEmpty);
    expect(names(move(TransitionKind.smooth, 0.7).$1), ['HIPASS']);
    expect(names(move(TransitionKind.smooth, 0.9).$1), ['REVERB', 'HIPASS']);
    expect(names(move(TransitionKind.quick, 0.8, seconds: 12).$1), ['DUB']);
    expect(names(move(TransitionKind.quick, 0.8, bpm: 174, seconds: 6).$1), ['ECHO']);
    expect(names(move(TransitionKind.cut, 0.8).$1), ['ROLL']);
    expect(names(move(TransitionKind.quick, 0.8, clash: true).$1), ['REVERB', 'SPIRAL']);
    expect(names(move(TransitionKind.filter, 0.8).$1), isEmpty);
    expect(names(move(TransitionKind.smooth, 1.0).$1), isEmpty);
  });

  test('the 0 to 10 setting goes from nothing, to filter only, to everything', () {
    expect(move(TransitionKind.cut, 0.8, level: 0), (0, 0.0));
    expect(names(move(TransitionKind.cut, 0.8, level: 2).$1), ['HIPASS']);
    expect(names(move(TransitionKind.cut, 0.8, level: 5).$1), ['ECHO']);
    expect(names(move(TransitionKind.cut, 0.8, level: 9).$1), ['ROLL']);
    expect(move(TransitionKind.cut, 0.8, level: 10).$2, greaterThan(move(TransitionKind.cut, 0.8, level: 7).$2));
  });
}
