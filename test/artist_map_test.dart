import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_map.dart';

void main() {
  test('playlist neighbours are ordered by how often they appear', () {
    expect(ArtistMap.ranked({'Wookie': 2, 'MJ Cole': 5, 'Sunship': 2}), ['MJ Cole', 'Sunship', 'Wookie']);
  });

  test('spacing and a single slip still match an artist', () {
    expect(ArtistMap.key('Hughman 2'), ArtistMap.key('hughman2'));
    expect(ArtistMap.closeTo(ArtistMap.key('Hughmen2'), ArtistMap.key('Hughman2')), isTrue);
    expect(ArtistMap.closeTo(ArtistMap.key('Highman & Metalfunkel'), ArtistMap.key('Hughman2')), isFalse);
  });

  test('names are placed from the middle out without overlapping', () {
    const area = Size(400, 700);
    final boxes = ArtistMap.layout(area, List.filled(25, const Size(120, 28))).whereType<Rect>().toList();
    expect(boxes.length, 25);
    expect(boxes.first.center, area.center(Offset.zero));
    for (var i = 0; i < boxes.length; i++) {
      expect(boxes[i].left >= 0 && boxes[i].right <= 400 && boxes[i].top >= 0 && boxes[i].bottom <= 700, isTrue);
      for (var j = i + 1; j < boxes.length; j++) {
        expect(boxes[i].overlaps(boxes[j]), isFalse);
      }
    }
  });

  test('artists who are alike end up in the same group', () {
    const links = [(1, 2), (2, 3), (1, 3), (4, 5), (5, 6), (4, 6)];
    final at = ArtistMap.cluster(7, links);
    expect(at.first, Offset.zero);
    double apart(int a, int b) => (at[a] - at[b]).distance;
    final within = [for (final (a, b) in links) apart(a, b)].reduce((x, y) => x + y) / links.length;
    final between = [for (final a in [1, 2, 3]) for (final b in [4, 5, 6]) apart(a, b)].reduce((x, y) => x + y) / 9;
    expect(within, lessThan(between / 2));

    const area = Size(400, 700);
    final boxes = ArtistMap.layout(area, List.filled(7, const Size(120, 28)), at).whereType<Rect>().toList();
    expect(boxes.length, 7);
    for (var i = 0; i < boxes.length; i++) {
      expect(boxes[i].left >= 0 && boxes[i].right <= 400 && boxes[i].top >= 0 && boxes[i].bottom <= 700, isTrue);
      for (var j = i + 1; j < boxes.length; j++) {
        expect(boxes[i].overlaps(boxes[j]), isFalse);
      }
    }
  });
}
