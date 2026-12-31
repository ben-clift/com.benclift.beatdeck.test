import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/suggest/artist_counts.dart';

void main() {
  test('choices are counted, kept and ranked', () async {
    SharedPreferences.setMockInitialValues({});
    final counts = ArtistCounts();
    await counts.add('Leftfield');
    await counts.add('Underworld');
    await counts.add('underworld');
    expect(counts.of('Underworld'), 2);
    final again = ArtistCounts();
    await again.load();
    expect([for (final t in again.top()) t.$2], [2, 1]);
  });
}
