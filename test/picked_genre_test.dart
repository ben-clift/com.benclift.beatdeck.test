import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/automix/genre_family.dart';

void main() {
  test('only the picked genre counts', () {
    const hipHop = ['hip hop', 'boom bap'];
    for (final ok in ['Hip-Hop', 'Hip-Hop/Rap', 'UK Hip Hop', 'Rap', 'Boom Bap']) {
      expect(isPickedGenre(ok, hipHop), isTrue, reason: ok);
    }
    for (final no in ['Techno', 'House', 'Melodic House & Techno', 'Electronic', 'Hip House', 'Trip Hop', '']) {
      expect(isPickedGenre(no, hipHop), isFalse, reason: no);
    }
    expect(isPickedGenre('Deep House', ['house']), isTrue);
    expect(isPickedGenre('Drum & Bass', ['drum and bass']), isTrue);
    expect(isPickedGenre('Dub Techno', ['dub']), isFalse);
  });
}
