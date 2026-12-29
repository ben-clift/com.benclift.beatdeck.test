import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/state/set_playlist.dart';

void main() {
  test('a swapped track takes the old one\'s place', () {
    final paths = ['a', 'b', 'c'];
    SetPlaylist.replaceIn(paths, 'b', 'x');
    expect(paths, ['a', 'x', 'c']);
    SetPlaylist.replaceIn(paths, 'a', null);
    expect(paths, ['x', 'c']);
    SetPlaylist.replaceIn(paths, 'x', 'c');
    expect(paths, ['c']);
  });

  test('a downloaded file is matched to its suggestion', () {
    expect(SetPlaylist.isSameTrack('Nas', 'N.Y. State of Mind', '01 - Nas - N.Y. State Of Mind.mp3'), isTrue);
    expect(SetPlaylist.isSameTrack('Bedouin, Kiko', 'Flight of Birds (Original Mix)', 'Bedouin - Flight Of Birds 8A.flac'), isTrue);
    expect(SetPlaylist.isSameTrack('Nas', 'The Message', 'Grandmaster Flash - The Message.mp3'), isFalse);
  });

  test('a file without an artist tag is named from the file', () {
    expect(SetPlaylist.nameOf('', 'x', '/m/04. Nas - The Message.mp3'), ('Nas', 'The Message'));
    expect(SetPlaylist.nameOf('Nas', 'Memory Lane', '/m/a.mp3'), ('Nas', 'Memory Lane'));
  });

  test('set playlist name carries the settings and the time', () {
    final at = DateTime(2026, 12, 29, 2, 4);
    expect(SetPlaylist.nameFor(['House', 'Techno'], bpmLo: 113, bpmHi: 135, at: at), 'House + Techno · 113-135 BPM · 29 Dec 02:04');
    expect(SetPlaylist.nameFor(['Breaks', 'Electro', 'Glitch'], decade: 1990, at: at), 'Breaks +2 · 1990s · 29 Dec 02:04');
    expect(SetPlaylist.nameFor([], at: at), 'Set · 29 Dec 02:04');
  });
}
