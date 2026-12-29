import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/state/last_play.dart';

void main() {
  test('the last play survives being saved', () {
    final p = LastPlay.decode(const LastPlay('/m/a.mp3', 133.5, ['/m/b.mp3']).encode())!;
    expect((p.path, p.position, p.next.single), ('/m/a.mp3', 133.5, '/m/b.mp3'));
    expect(p.resumeAt(300), 133.5);
    expect(p.resumeAt(150), 105);
    expect(LastPlay.decode(null), isNull);
  });
}
