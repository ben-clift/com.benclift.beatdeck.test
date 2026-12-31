import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_map.dart';

void main() {
  test('the year comes from the release date', () {
    expect(ArtistMap.yearOf('1994-05-02'), 1994);
    expect(ArtistMap.yearOf('null'), 0);
    expect(ArtistMap.yearOf(''), 0);
  });
}
