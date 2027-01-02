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

  test('each site gives a set its links', () {
    final h = ArtistSets.fromHearThis('Carl Cox', [
      {'title': 'Carl Cox Global', 'duration': '6710', 'downloadable': '0', 'download_url': '', 'stream_url': 'https://h/listen', 'permalink_url': 'https://h/p', 'user': {'username': 'x'}},
    ]);
    expect(h.single.stream, 'https://h/listen');
    expect(h.single.download, isEmpty);
    final m = ArtistSets.fromMixcloud('Carl Cox', [
      {'name': 'Carl Cox Live', 'audio_length': 3600, 'url': 'https://m/p', 'user': {'name': 'x'}},
    ]);
    expect(m.single.stream, isEmpty);
    final a = ArtistSets.fromArchive('Carl Cox', 'item', 'Carl Cox Mix', 'x', [
      {'name': 'short.mp3', 'length': '3:00'},
      {'name': 'Full Mix.mp3', 'length': '1859.06'},
    ]);
    expect(a!.download, 'https://archive.org/download/item/Full%20Mix.mp3');
    expect(ArtistSets.fromArchive('Carl Cox', 'i', 'Carl Cox', 'x', [{'name': 'a.mp3', 'length': '200'}]), isNull);
  });

  test('remixes are told apart from tracks', () {
    expect(ArtistSets.isRemix('Inferno (Carl Cox Remix)'), isTrue);
    expect(ArtistSets.isRemix('Phat Beat (Re-Edit)'), isTrue);
    expect(ArtistSets.isRemix('Phoebus Apollo'), isFalse);
  });
}
