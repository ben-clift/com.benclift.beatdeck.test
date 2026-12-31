import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/auto_fx.dart';
import 'package:sidedeck/automix/transition_style.dart';
import 'package:sidedeck/state/dj_controller.dart';

List<String> at(TransitionKind kind, double t, {double bpm = 124, double seconds = 30, bool clash = false}) {
  final mask = autoFxMove(kind: kind, bpm: bpm, seconds: seconds, clash: clash, t: t).$1;
  return [for (var i = 0; i < DjController.fxNames.length; i++) if (mask & (1 << i) != 0) DjController.fxNames[i]];
}

void main() {
  test('each kind of mix gets its own effects', () {
    expect(at(TransitionKind.smooth, 0.3), isEmpty);
    expect(at(TransitionKind.smooth, 0.7), ['HIPASS']);
    expect(at(TransitionKind.smooth, 0.9), ['REVERB', 'HIPASS']);
    expect(at(TransitionKind.quick, 0.8, seconds: 12), ['DUB']);
    expect(at(TransitionKind.quick, 0.8, bpm: 174, seconds: 6), ['ECHO']);
    expect(at(TransitionKind.cut, 0.8), ['ROLL']);
    expect(at(TransitionKind.quick, 0.8, clash: true), ['REVERB', 'SPIRAL']);
    expect(at(TransitionKind.filter, 0.8), isEmpty);
    expect(at(TransitionKind.smooth, 1.0), isEmpty);
  });
}
