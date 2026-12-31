import 'package:sidedeck/automix/genre_family.dart';

/// Reggae and dub names: their files are often untagged or tagged oddly.
const _reggaeWords = ['reggae', 'dub', 'dancehall', 'ragga', 'ska', 'rocksteady', 'roots reggae', 'lovers rock', 'steppers', 'uk dub', 'rockers', 'digital dancehall'];
const _reggaeArtists = [
  'king tubby', 'lee scratch perry', 'lee perry', 'scientist', 'mad professor', 'iration steppas', 'aba shanti', 'adrian sherwood',
  'jah shaka', 'channel one', 'augustus pablo', 'bob marley', 'burning spear', 'black uhuru', 'steel pulse', 'dennis brown',
  'gregory isaacs', 'horace andy', 'prince jammy', 'the upsetters', 'sly and robbie', 'mungos hi fi',
];

String _plain(String s) => s.toLowerCase().replaceAll(RegExp(r'''["'`’‘“”]'''), '').replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Whether a track on the phone answers a request for [genre]. For reggae and
/// dub the whole family counts, and so do the known artists, tag or no tag.
/// "Dub" in a title does not count: a dub mix is often a house or trance track.
bool ownedFits(String genre, {required String tag, required String artist, required String fileName}) {
  final g = _plain(genre);
  if (g.isEmpty) return false;
  if (!_reggaeWords.contains(g)) return isPickedGenre(tag, [genre]);
  if (isPickedGenre(tag, _reggaeWords)) return true;
  final who = ' ${_plain('$artist $fileName')} ';
  return _reggaeArtists.any((a) => who.contains(' $a '));
}
