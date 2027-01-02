import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/set_flow.dart';
import 'package:sidedeck/suggest/set_ideas.dart';

void main() {
  SetIdea idea(int n, {required bool theirs, double bpm = 124, String label = ''}) => SetIdea(
        track: (id: n, title: 't$n', by: theirs ? 'Them' : 'Other $n', preview: '', page: '', year: 0),
        bpm: bpm,
        label: label,
        seconds: 300,
        theirs: theirs,
      );

  test('labels match with or without the usual words', () {
    final theirs = {SetIdeas.labelKey('Defected Records')};
    expect(SetIdeas.labelMatch('Defected', theirs), 2);
    expect(SetIdeas.labelMatch('Defected Broadcasting', theirs), 1);
    expect(SetIdeas.labelMatch('Toolroom', theirs), 0);
    expect(SetIdeas.labelMatch('', theirs), 0);
  });

  test('a set is mostly other artists, near the tempo', () {
    final pool = [
      for (var i = 0; i < 20; i++) idea(i, theirs: true),
      for (var i = 20; i < 50; i++) idea(i, theirs: false),
      idea(99, theirs: false, bpm: 170),
    ];
    final set = SetIdeas.pick(pool, {}, FlowArc.journey, 45, random: Random(1));
    expect(set, isNotEmpty);
    expect(set.any((i) => i.track.id == 99), isFalse);
    final own = set.where((i) => i.theirs).length;
    expect(own, lessThan(set.length - own));
  });
}
