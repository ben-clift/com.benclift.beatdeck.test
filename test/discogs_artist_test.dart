import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/discogs_artist.dart';

void main() {
  test('the artist and style names Discogs uses', () {
    expect(DiscogsArtist.artistOf('Surgeon (2) - Force + Form'), 'Surgeon');
    expect(DiscogsArtist.artistOf('Various - Best Of'), '');
    expect(DiscogsArtist.styleName('drum and bass'), 'Drum n Bass');
    expect(DiscogsArtist.styleName('deep house'), 'Deep House');
  });

  test('only the artist\'s own tracks and remixes come off a compilation', () {
    final tracks = DiscogsArtist.fromRelease('Surgeon', {
      'id': 5,
      'year': 1999,
      'artists': [{'name': 'Various'}],
      'videos': [{'title': 'Surgeon - Magneze', 'uri': 'https://youtu.be/x'}],
      'tracklist': [
        {'type_': 'heading', 'title': 'Side A'},
        {'type_': 'track', 'title': 'Magneze', 'artists': [{'name': 'Surgeon (2)'}]},
        {'type_': 'track', 'title': 'Other', 'artists': [{'name': 'Someone'}]},
        {'type_': 'track', 'title': 'Theirs (Surgeon Remix)', 'artists': [{'name': 'Someone'}]},
      ],
    });
    expect([for (final t in tracks) t.title], ['Magneze', 'Theirs (Surgeon Remix)']);
    expect(tracks.first.page, 'https://youtu.be/x');
    expect(tracks.last.page, 'https://www.discogs.com/release/5');
    expect(DiscogsArtist.merge(tracks, tracks).length, 2);
  });
}
