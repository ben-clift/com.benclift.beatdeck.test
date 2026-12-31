import 'package:sidedeck/automix/genre_family.dart';
import 'package:sidedeck/suggest/owned_picks.dart';

/// Whether a track the app found by itself belongs with the genres you chose.
///
/// Reggae and dub are strict: the tag has to say so, or the artist be a known
/// one; an untagged track must at least be slow. Elsewhere only a clearly
/// different family is kept out.
bool fitsPicked(List<String> picked, {required String tag, required String artist, required String fileName, double bpm = 0}) {
  if (picked.isEmpty) return true;
  if (picked.every((p) => genreFamily(p) == 'dub')) {
    if (ownedFits('reggae', tag: tag, artist: artist, fileName: fileName)) return true;
    return tag.trim().isEmpty && bpm <= 115;
  }
  return tag.trim().isEmpty || picked.any((p) => genresSimilar(p, tag));
}
