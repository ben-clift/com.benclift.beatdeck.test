import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/dj_picks.dart';

void main() {
  test('tracks seen in more places come first', () {
    final out = DjPicks.rank([
      (('A', 'One'), 0.5),
      (('B', 'Two'), 3),
      (('b', 'two'), 3),
      (('C', 'Three'), 3),
      (('', 'No artist'), 9),
    ]);
    expect(out, [('B', 'Two'), ('C', 'Three'), ('A', 'One')]);
  });

  test('a year takes that year and the two before', () {
    expect(DjPicks.fitsYear(2019, 2019), isTrue);
    expect(DjPicks.fitsYear(2017, 2019), isTrue);
    expect(DjPicks.fitsYear(2016, 2019), isFalse);
    expect(DjPicks.fitsYear(2020, 2019), isFalse);
    expect(DjPicks.fitsYear(0, 2019), isFalse);
  });

  test('a playlist counts for a DJ only when it names them in whole words', () {
    expect(DjPicks.namesDj('Lee Burridge - Sunrise Selection', 'lee burridge'), isTrue);
    expect(DjPicks.namesDj('Best of LEE_BURRIDGE 2026', 'Lee Burridge'), isTrue);
    expect(DjPicks.namesDj('Lee Scratch Perry', 'Lee Burridge'), isFalse);
    expect(DjPicks.namesDj('Sashay classics', 'Sasha'), isFalse);
    expect(DjPicks.namesDj('anything', '  '), isFalse);
  });
}
