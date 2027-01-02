import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_map.dart';

void main() {
  test('years are sampled across the range', () {
    expect(ArtistMap.sampleYears(2014, 2014), [2014]);
    expect(ArtistMap.sampleYears(2014, 2016), [2014, 2015, 2016]);
    final wide = ArtistMap.sampleYears(1988, 2018);
    expect(wide.length, 6);
    expect(wide.first, 1988);
    expect(wide.last, 2018);
  });
}
