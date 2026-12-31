import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/picked_fit.dart';

void main() {
  bool fits(List<String> picked, {String tag = '', String file = '', double bpm = 0}) =>
      fitsPicked(picked, tag: tag, artist: '', fileName: file, bpm: bpm);

  test('a reggae set keeps out indie dance and hardstyle', () {
    const reggae = ['reggae', 'dub', 'ragga'];
    expect(fits(reggae, tag: 'Indie Dance'), isFalse);
    expect(fits(reggae, tag: 'Dance', bpm: 170), isFalse);
    expect(fits(reggae, bpm: 170), isFalse);
    expect(fits(reggae, tag: 'Roots Reggae', bpm: 168), isTrue);
    expect(fits(reggae, file: '05 - Gregory Isaacs - Top Ten.flac', bpm: 132), isTrue);
    expect(fits(reggae, bpm: 90), isTrue);
  });

  test('other genres only keep out clearly different music', () {
    expect(fits(['house'], tag: 'Disco'), isTrue);
    expect(fits(['house'], tag: 'Drum & Bass'), isFalse);
    expect(fits(['house'], tag: 'Dance'), isTrue);
    expect(fits([], tag: 'Metal'), isTrue);
  });
}
