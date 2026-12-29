import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_map.dart';

void main() {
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
}
