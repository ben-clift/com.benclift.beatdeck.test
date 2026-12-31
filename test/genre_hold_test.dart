import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/genre_hold.dart';

void main() {
  test('a long journey stays longer on each genre', () {
    expect(GenreHold.stayFor(240, journey: true).inMinutes, 40);
    expect(GenreHold.stayFor(60, journey: true).inMinutes, 20);
    expect(GenreHold.stayFor(480, journey: false).inMinutes, 20);
  });

  test('one genre is held for twenty minutes, then a related one', () {
    final hold = GenreHold();
    const pool = ['reggae', 'ska', 'dub'];
    final start = DateTime(2027);
    for (var m = 0; m < 20; m += 3) {
      expect(hold.pick(pool, start.add(Duration(minutes: m))), 'reggae');
    }
    expect(hold.pick(pool, start.add(const Duration(minutes: 20))), 'dub');
    expect(hold.pick(['techno'], start.add(const Duration(minutes: 21))), 'techno');
  });
}
