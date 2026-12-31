import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_map.dart';

void main() {
  test('the closest artists take turns', () {
    expect(ArtistMap.inTurn([['a1', 'a2'], ['b1'], ['c1', 'c2']]), ['a1', 'b1', 'c1', 'a2', 'c2']);
    expect(ArtistMap.inTurn(<List<String>>[]), isEmpty);
  });
}
