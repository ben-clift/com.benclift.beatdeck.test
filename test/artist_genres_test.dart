import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_map.dart';

void main() {
  test("an artist's genres are the ones the app knows, most used first", () {
    expect(
        ArtistMap.knownGenres([
          {'name': 'british', 'count': 9},
          {'name': 'Techno', 'count': 1},
          {'name': 'trance', 'count': 4},
        ]),
        ['trance', 'techno']);
  });
}
