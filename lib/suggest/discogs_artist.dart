import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/debug/debug_log.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/discover.dart';

typedef DiscogsFound = ({List<ArtistTrack> tracks, List<String> labels});

/// An artist's tracks and labels from Discogs, which lists much that never
/// reached the streaming sites. Needs the free personal token; each artist is
/// asked about at most once a week.
class DiscogsArtist {
  static const _ua = 'BeatDeck/1.0 (personal DJ app)';

  static Future<bool> get ready async {
    if (Discover.token.isEmpty) await Discover.loadToken();
    return Discover.token.isNotEmpty;
  }

  static Future<Map> _get(String path, [Map<String, String>? query]) async {
    final r = await http.get(Uri.https('api.discogs.com', path, query),
        headers: {'User-Agent': _ua, 'Authorization': 'Discogs token=${Discover.token}'}).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('Discogs answered ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map;
  }

  /// Discogs numbers namesakes: "Surgeon (2)".
  static String plain(String name) => name.replaceFirst(RegExp(r'\s*\(\d+\)$'), '').replaceFirst(RegExp(r'\*$'), '').trim();

  /// Discogs' name for a genre or style.
  static String styleName(String genre) {
    const odd = {'drum and bass': 'Drum n Bass', 'hip hop': 'Hip Hop', 'uk garage': 'UK Garage', 'r&b': 'RnB/Swing', 'disco': 'Disco'};
    final g = genre.toLowerCase();
    return odd[g] ?? g.split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
  }

  /// "Surgeon - Tresor 2" gives Surgeon; nothing for compilations.
  static String artistOf(String title) {
    final i = title.indexOf(' - ');
    if (i <= 0) return '';
    final a = plain(title.substring(0, i));
    return a.toLowerCase() == 'various' ? '' : a;
  }

  /// Who made the most wanted [genre] releases of [year], with a score each:
  /// the higher up Discogs lists a release, the more it counts.
  static Future<Map<String, int>> topOf(String genre, int year) async {
    final out = <String, int>{};
    if (!await ready) return out;
    final name = styleName(genre);
    try {
      // Most names are styles ("House"); the broad ones are genres ("Hip Hop").
      for (final kind in ['style', 'genre']) {
        final got = await _get('/database/search', {'type': 'release', kind: name, 'year': '$year', 'sort': 'want', 'sort_order': 'desc', 'per_page': '50'});
        final results = (got['results'] as List? ?? const []).cast<Map>();
        for (var i = 0; i < results.length; i++) {
          final a = artistOf('${results[i]['title']}');
          if (a.isNotEmpty) out[a] = (out[a] ?? 0) + (i < 15 ? 3 : 2);
        }
        if (out.isNotEmpty) break;
      }
    } catch (e) {
      DebugLog.add('discogs', 'top of $name $year failed: $e');
    }
    return out;
  }

  /// The artist's tracks on one release, each with its video when listed.
  static List<ArtistTrack> fromRelease(String artist, Map release) {
    final want = ArtistMap.key(artist);
    List<String> names(Object? list) => [for (final a in (list as List? ?? const []).cast<Map>()) plain('${a['name']}')];
    bool has(List<String> who) => who.any((n) => ArtistMap.key(n) == want);
    final main = names(release['artists']);
    final videos = (release['videos'] as List? ?? const []).cast<Map>();
    final year = (release['year'] as num?)?.toInt() ?? 0;
    final out = <ArtistTrack>[];
    for (final t in (release['tracklist'] as List? ?? const []).cast<Map>()) {
      final title = '${t['title'] ?? ''}'.trim();
      if (title.isEmpty || (t['type_'] != null && t['type_'] != 'track')) continue;
      final own = names(t['artists']);
      // On a compilation only their own tracks count; a remix by them counts.
      if (!has(own.isEmpty ? main : own) && !has(names(t['extraartists'])) && !ArtistMap.key(title).contains(want)) continue;
      final k = ArtistMap.key(title);
      final video = videos.where((v) => k.length >= 4 && ArtistMap.key('${v['title']}').contains(k));
      out.add((
        id: 0,
        title: title,
        by: (own.isEmpty ? main : own).join(', '),
        preview: '',
        page: video.isNotEmpty ? '${video.first['uri']}' : 'https://www.discogs.com/release/${release['id']}',
        year: year,
      ));
    }
    return out;
  }

  static Future<DiscogsFound> find(String artist) async {
    const none = (tracks: <ArtistTrack>[], labels: <String>[]);
    if (!await ready) return none;
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = 'discogs_artist1|${artist.trim().toLowerCase()}';
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return (
          tracks: [for (final t in hit['t'] as List) (id: 0, title: '${t[0]}', by: '${t[1]}', preview: '', page: '${t[2]}', year: t[3] as int)],
          labels: (hit['l'] as List).cast<String>(),
        );
      }
    } catch (_) {}
    try {
      final got = await _get('/database/search', {'type': 'release', 'artist': artist, 'per_page': '40', 'sort': 'year', 'sort_order': 'desc'});
      final results = (got['results'] as List? ?? const []).cast<Map>();
      final labels = <String, int>{};
      final tracks = <String, ArtistTrack>{};
      final seen = <String>{};
      var asked = 0;
      for (final r in results) {
        // One pressing of each release is enough.
        if (asked >= 15) break;
        if (!seen.add(ArtistMap.key('${r['title']}'))) continue;
        asked++;
        try {
          final release = await _get('/releases/${r['id']}');
          final found = fromRelease(artist, release);
          for (final t in found) {
            tracks.putIfAbsent(ArtistMap.key('${t.by} ${t.title}'), () => t);
          }
          if (found.isNotEmpty) {
            for (final l in (release['labels'] as List? ?? const []).cast<Map>().take(1)) {
              final name = plain('${l['name']}');
              if (name.isNotEmpty && !name.startsWith('Not On Label')) labels[name] = (labels[name] ?? 0) + 1;
            }
          }
        } catch (e) {
          DebugLog.add('discogs', 'release skipped: $e');
        }
        // Discogs allows 60 requests a minute.
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      final top = labels.keys.toList()..sort((a, b) => labels[b]!.compareTo(labels[a]!));
      final out = (tracks: tracks.values.toList(), labels: top.take(6).toList());
      if (out.tracks.isNotEmpty) {
        await prefs.setString(cacheKey, jsonEncode({
          'at': DateTime.now().millisecondsSinceEpoch,
          't': [for (final t in out.tracks) [t.title, t.by, t.page, t.year]],
          'l': out.labels,
        }));
      }
      return out;
    } catch (e) {
      DebugLog.add('discogs', 'artist lookup failed: $e');
      return none;
    }
  }

  /// [first] plus the tracks in [more] it does not already have.
  static List<ArtistTrack> merge(List<ArtistTrack> first, List<ArtistTrack> more) {
    final have = {for (final t in first) ArtistMap.key(t.title)};
    return [...first, for (final t in more) if (have.add(ArtistMap.key(t.title))) t];
  }
}
