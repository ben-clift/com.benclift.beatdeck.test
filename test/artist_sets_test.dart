import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/artist_sets.dart';

void main() {
  test('only long tracks that name the artist count as sets', () {
    final sets = ArtistSets.fromAudius('Carl Cox', [
      {'id': 'a', 'title': 'Carl Cox live', 'duration': 3600, 'permalink': '/x/a', 'is_downloadable': false, 'user': {'name': 'Someone'}},
      {'id': 'b', 'title': 'Carl Cox - Inferno', 'duration': 500, 'permalink': '/x/b', 'user': {'name': 'Someone'}},
      {'id': 'c', 'title': 'Friday mix', 'duration': 3600, 'permalink': '/x/c', 'user': {'name': 'Someone'}},
      {'id': 'd', 'title': 'Friday mix', 'duration': 3600, 'permalink': '/x/d', 'is_downloadable': true, 'user': {'name': 'Carl Cox'}},
    ]);
    expect([for (final s in sets) s.page], ['https://audius.co/x/a', 'https://audius.co/x/d']);
    expect(sets.first.download, isEmpty);
    expect(sets.last.download, contains('/d/download'));
  });

  test('remixes are told apart from tracks', () {
    expect(ArtistSets.isRemix('Inferno (Carl Cox Remix)'), isTrue);
    expect(ArtistSets.isRemix('Phat Beat (Re-Edit)'), isTrue);
    expect(ArtistSets.isRemix('Phoebus Apollo'), isFalse);
  });
}
