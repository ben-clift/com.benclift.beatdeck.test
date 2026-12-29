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

  test('set playlist name carries the settings and the time', () {
    final at = DateTime(2026, 12, 29, 2, 4);
    expect(SetPlaylist.nameFor(['House', 'Techno'], bpmLo: 113, bpmHi: 135, at: at), 'House + Techno · 113-135 BPM · 29 Dec 02:04');
    expect(SetPlaylist.nameFor(['Breaks', 'Electro', 'Glitch'], decade: 1990, at: at), 'Breaks +2 · 1990s · 29 Dec 02:04');
    expect(SetPlaylist.nameFor([], at: at), 'Set · 29 Dec 02:04');
  });
}
