import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/cloud/song_key.dart';

void main() {
  test('copies of one song match, other versions do not', () {
    expect(songKey('Sono - Keep Control (Eats Everything Rework)  - 8A - 123.0.mp3'),
        songKey('Sono - Keep Control (Eats Everything Rework) - 8A - 123.0.mp3'));
    expect(songKey("2. Dean Turnley - Actin' Tough (Original Mix).flac"),
        songKey('Dean Turnley - Actin_ Tough (Original Mix) - 4A - 140.0.mp3'));
    expect(songKey('Dean Turnley - Actin Tough (Marcus Wiles Edit) 133.mp3'),
        isNot(songKey('Dean Turnley - Actin Tough.mp3')));
    expect(songKey('Nicone, Janes - Hype Is Not (Extended Mix) - www.djsoundtop.com - 9A - 127.0.flac'),
        songKey('Nicone, Janes - Hype Is Not (Extended Mix).mp3'));
    expect(songKey('A - Song.mp3'), isNot(songKey('B - Song.mp3')));
  });
}
