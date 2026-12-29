import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/dj_suggest.dart';

void main() {
  test('DJ suggestions follow the genres and the scene', () {
    expect(suggestDjs(['Burning Man house'], scene: 2), ['Lee Burridge', 'Sébastien Léger', 'Bedouin']);
    expect(suggestDjs(['Techno', 'Trance'], scene: 1, want: 3), ['Charlotte de Witte', 'Armin van Buuren', 'Adam Beyer']);
    expect(suggestDjs(['Punk & metal']), isEmpty);
    expect(suggestDjs([]), isEmpty);
  });
}
