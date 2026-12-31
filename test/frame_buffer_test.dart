import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/soulseek/protocol.dart';

void main() {
  test('half a message from a dropped connection is forgotten on clear', () {
    final buf = FrameBuffer()..add([200, 0, 0, 0, 1, 2]);
    expect(buf.next(), isNull);
    buf.clear();
    buf.add([1, 0, 0, 0, 7]);
    expect(buf.next(), [7]);
  });
}
