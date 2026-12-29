import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/dj_picks.dart';

void main() {
  test('a playlist counts for a DJ only when it names them in whole words', () {
    expect(DjPicks.namesDj('Lee Burridge - Sunrise Selection', 'lee burridge'), isTrue);
    expect(DjPicks.namesDj('Best of LEE_BURRIDGE 2026', 'Lee Burridge'), isTrue);
    expect(DjPicks.namesDj('Lee Scratch Perry', 'Lee Burridge'), isFalse);
    expect(DjPicks.namesDj('Sashay classics', 'Sasha'), isFalse);
    expect(DjPicks.namesDj('anything', '  '), isFalse);
  });
}
