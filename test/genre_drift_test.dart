import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/genre_drift.dart';

void main() {
  test('it moves only to a related genre, every few tracks', () {
    final drift = GenreDrift('house', every: 2, random: Random(1));
    var from = 'house';
    for (var i = 0; i < 40; i++) {
      final step = drift.onTrack();
      if (i.isEven) {
        expect(step, isNull);
        continue;
      }
      expect(step!.first, from);
      expect(relatedGenres(from), contains(step.last));
      from = step.last;
    }
  });

  test('bands never drift into electronic music', () {
    const bands = {'indie rock', 'rock', 'alternative', 'punk', 'metal', 'post punk', 'new wave', 'goth'};
    for (final g in bands) {
      expect(bands.containsAll(relatedGenres(g)), isTrue);
    }
  });
}
