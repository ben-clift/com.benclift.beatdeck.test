import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/owned_picks.dart';

void main() {
  bool fits(String genre, {String tag = '', String artist = '', String file = ''}) =>
      ownedFits(genre, tag: tag, artist: artist, fileName: file);

  test('a reggae request finds reggae you already have', () {
    expect(fits('reggae', tag: 'Dub'), isTrue);
    expect(fits('Dub', tag: 'Roots Reggae'), isTrue);
    expect(fits('reggae', file: '06. King Tubby - A Closer Dub.flac'), isTrue);
    expect(fits('dub', artist: 'Lee "Scratch" Perry'), isTrue);
  });

  test('a dub mix of something else is not reggae', () {
    expect(fits('reggae', tag: 'Trance', file: '07 real gone crazy dub.flac'), isFalse);
    expect(fits('reggae'), isFalse);
  });

  test('other genres go by the tag', () {
    expect(fits('techno', tag: 'Techno'), isTrue);
    expect(fits('techno', tag: 'House'), isFalse);
  });
}
