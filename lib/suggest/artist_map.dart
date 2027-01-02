import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/suggest/discogs_artist.dart';
import 'package:sidedeck/suggest/genres.dart';

/// Artists like a given one (Deezer's "related artists"), and where to put
/// their names so the closest sit nearest the middle.
/// One track as Deezer lists it. [preview] is empty when there is no stream;
/// [year] is 0 when Deezer gives no date.
typedef ArtistTrack = ({int id, String title, String by, String preview, String page, int year});

class ArtistMap {
  static Future<dynamic> _get(Uri url) async {
    final r = await http.get(url).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// A name with case, spacing and punctuation taken out, so "Hughman 2"
  /// and "hughman2" are the same artist.
  static String key(String name) => name.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  /// True when the two keys differ by one slip of the finger (two in a long name).
  static bool closeTo(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final row = List<int>.filled(b.length + 1, i);
      for (var j = 1; j <= b.length; j++) {
        row[j] = math.min(math.min(row[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
      }
      prev = row;
    }
    return prev[b.length] <= (b.length >= 10 ? 2 : (b.length >= 5 ? 1 : 0));
  }

  static Future<List<Map>> _list(String path, [Map<String, String>? query]) async =>
      (((await _get(Uri.https('api.deezer.com', path, query)))['data'] as List?) ?? const []).cast<Map>();

  /// Looks for the artist under several spellings, then among track credits.
  /// [artist] is null when nothing is close enough; [others] are names to offer.
  static Future<({Map? artist, List<String> others})> find(String name) async {
    final typed = name.trim();
    final want = key(typed);
    final spaced = typed.replaceAllMapped(RegExp(r'(?<=[A-Za-z])(?=\d)|(?<=\d)(?=[A-Za-z])|(?<=[a-z])(?=[A-Z])'), (_) => ' ');
    final seen = <String, Map>{};
    for (final q in <String>{typed, typed.replaceAll(' ', ''), spaced}) {
      for (final a in await _list('/search/artist', {'q': q, 'limit': '25'})) {
        if (key('${a['name']}') == want) return (artist: a, others: const <String>[]);
        seen.putIfAbsent(key('${a['name']}'), () => a);
      }
    }
    for (final q in <String>{typed, 'artist:"${typed.replaceAll('"', '')}"'}) {
      for (final t in await _list('/search', {'q': q, 'limit': '100'})) {
        final a = t['artist'] as Map?;
        if (a == null) continue;
        if (key('${a['name']}') == want) return (artist: a, others: const <String>[]);
        seen.putIfAbsent(key('${a['name']}'), () => a);
      }
    }
    for (final e in seen.entries) {
      if (closeTo(e.key, want)) return (artist: e.value, others: const <String>[]);
    }
    return (artist: null, others: [for (final a in seen.values.take(8)) '${a['name']}']);
  }

  /// Who turns up alongside [name] in playlists named after them, most often
  /// first. For artists Deezer has no "related artists" for.
  static Future<List<String>> fromPlaylists(String name) async {
    final want = key(name);
    if (want.length < 4) return const []; // too short to trust a title match
    final lists = [
      for (final p in await _list('/search/playlist', {'q': name, 'limit': '50'}))
        if (key('${p['title']}').contains(want)) p,
    ];
    final seen = <String, int>{};
    for (final p in lists.take(12)) {
      final here = <String>{
        for (final t in await _list('/playlist/${p['id']}/tracks', {'limit': '100'})) '${(t['artist'] as Map?)?['name']}',
      };
      for (final a in here) {
        if (key(a) != want && a != 'null' && a != 'Various Artists') seen[a] = (seen[a] ?? 0) + 1;
      }
    }
    return ranked(seen);
  }

  /// Up to 24 names, most counted first.
  static List<String> ranked(Map<String, int> counts) {
    final names = counts.keys.toList()
      ..sort((a, b) {
        final c = counts[b]!.compareTo(counts[a]!);
        return c != 0 ? c : a.toLowerCase().compareTo(b.toLowerCase());
      });
    return names.take(24).toList();
  }

  /// The artist as spelled by the source, and up to 24 like them, closest
  /// first. A null name means not found, with close names in the list. The
  /// last value is true when they came from playlists. Asked at most once a
  /// week.
  static Future<(String?, List<String>, bool)> near(String name) async {
    final cacheKey = 'artist_map3|${name.trim().toLowerCase()}';
    final prefs = await SharedPreferences.getInstance();
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return (hit['name'] as String, (hit['near'] as List).cast<String>(), hit['lists'] == true);
      }
    } catch (_) {}
    final found = await find(name);
    final artist = found.artist;
    if (artist == null) return (null, found.others, false);
    final rel = await _list('/artist/${artist['id']}/related', {'limit': '24'});
    var alike = [for (final a in rel) '${a['name']}'];
    final lists = alike.isEmpty;
    if (lists) alike = await fromPlaylists('${artist['name']}');
    final out = ('${artist['name']}', alike, lists && alike.isNotEmpty);
    await prefs.setString(
        cacheKey, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'name': out.$1, 'near': out.$2, 'lists': out.$3}));
    return out;
  }

  /// Which of the artists around [name] are also like each other, as pairs of
  /// names. Empty when the map came from playlists. Asked at most once a week.
  static Future<List<(String, String)>> links(String name) async {
    final cacheKey = 'artist_links1|${name.trim().toLowerCase()}';
    final prefs = await SharedPreferences.getInstance();
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return [for (final p in (hit['pairs'] as List)) ('${p[0]}', '${p[1]}')];
      }
    } catch (_) {}
    final artist = (await find(name)).artist;
    if (artist == null) return const [];
    final rel = await _list('/artist/${artist['id']}/related', {'limit': '24'});
    final shown = {for (final a in rel) key('${a['name']}'): '${a['name']}'};
    final pairs = <(String, String)>{};
    var missed = false;
    // A few at a time, to stay inside Deezer's request limit.
    for (var i = 0; i < rel.length; i += 6) {
      await Future.wait([
        for (final a in rel.skip(i).take(6))
          () async {
            try {
              for (final b in await _list('/artist/${a['id']}/related', {'limit': '24'})) {
                final other = shown[key('${b['name']}')];
                if (other != null && other != '${a['name']}') pairs.add(('${a['name']}', other));
              }
            } catch (_) {
              missed = true;
            }
          }(),
      ]);
    }
    if (!missed) {
      await prefs.setString(
          cacheKey, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'pairs': [for (final p in pairs) [p.$1, p.$2]]}));
    }
    return pairs.toList();
  }

  /// The genres the app knows among an artist's MusicBrainz tags, most used
  /// first, up to eight.
  static List<String> knownGenres(List<Map> tags) {
    final sorted = [...tags]..sort((a, b) => ((b['count'] as num?) ?? 0).compareTo((a['count'] as num?) ?? 0));
    final known = {for (final g in genreGroups) for (final i in g.$2) i.name};
    return [
      for (final t in sorted)
        if (known.contains('${t['name']}'.toLowerCase())) '${t['name']}'.toLowerCase(),
    ].take(8).toList();
  }

  /// Every genre [name] works in, to move across from. Asked at most once a
  /// week.
  static Future<List<String>> genresOf(String name) async {
    final cacheKey = 'artist_genres1|${name.trim().toLowerCase()}';
    final prefs = await SharedPreferences.getInstance();
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return (hit['v'] as List).cast<String>();
      }
    } catch (_) {}
    final url = Uri.https('musicbrainz.org', '/ws/2/artist/', {'query': 'artist:"${name.replaceAll('"', '')}"', 'fmt': 'json', 'limit': '1'});
    final r = await http.get(url, headers: const {'User-Agent': 'BeatDeck/1.0 (personal DJ app)'}).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final found = (jsonDecode(utf8.decode(r.bodyBytes))['artists'] as List?) ?? const [];
    var out = const <String>[];
    if (found.isNotEmpty && key('${(found.first as Map)['name']}') == key(name)) {
      out = knownGenres((((found.first as Map)['tags'] as List?) ?? const []).cast<Map>());
    }
    await prefs.setString(cacheKey, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'v': out}));
    return out;
  }

  /// The best known tracks of the artists most like [name], as (artist,
  /// title), one from each in turn so the closest come first.
  static Future<List<(String, String)>> closestTracks(String name) async {
    final alike = (await near(name)).$2.take(6).toList();
    final each = <List<(String, String)>>[];
    for (final other in alike) {
      try {
        final artist = (await find(other)).artist;
        if (artist == null) continue;
        each.add([for (final t in await _list('/artist/${artist['id']}/top', {'limit': '5'})) ('${artist['name']}', '${t['title']}')]);
      } catch (_) {} // the others still do
    }
    return inTurn(each);
  }

  /// The first of each list, then the second of each, and so on.
  static List<T> inTurn<T>(List<List<T>> lists) => [
        for (var i = 0; lists.any((l) => i < l.length); i++)
          for (final l in lists)
            if (i < l.length) l[i],
      ];

  /// The year of a "1994-05-02" release date, or 0.
  static int yearOf(String date) => date.length < 4 ? 0 : (int.tryParse(date.substring(0, 4)) ?? 0);

  /// The years [name] released music. Asked at most once a week.
  static Future<Set<int>> years(String name) async {
    final cacheKey = 'artist_years1|${name.trim().toLowerCase()}';
    final prefs = await SharedPreferences.getInstance();
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return (hit['v'] as List).cast<int>().toSet();
      }
    } catch (_) {}
    final artist = (await find(name)).artist;
    final out = <int>{
      if (artist != null)
        for (final a in await _list('/artist/${artist['id']}/albums', {'limit': '100'})) yearOf('${a['release_date']}'),
    }..remove(0);
    await prefs.setString(cacheKey, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'v': out.toList()}));
    return out;
  }

  /// Up to six years spread over [from] to [to], both ends included.
  static List<int> sampleYears(int from, int to) {
    final n = math.min(6, to - from + 1);
    return [for (var i = 0; i < n; i++) n == 1 ? from : from + ((to - from) * i / (n - 1)).round()];
  }

  /// The artists who turn up most in [genre] playlists of those years and
  /// who also released something then. Saved for a week.
  static Future<List<String>> topIn(String genre, int from, int to) async {
    final withDiscogs = await DiscogsArtist.ready;
    final cacheKey = 'genre_years2|${genre.toLowerCase()}|$from|$to${withDiscogs ? '|discogs' : ''}';
    final prefs = await SharedPreferences.getInstance();
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return (hit['v'] as List).cast<String>();
      }
    } catch (_) {}
    final counts = <String, int>{};
    // Artists Discogs dates to these years need no second check.
    final dated = <String>{};
    for (final year in sampleYears(from, to)) {
      for (final e in (await DiscogsArtist.topOf(genre, year)).entries) {
        counts[e.key] = (counts[e.key] ?? 0) + e.value;
        dated.add(e.key);
      }
      try {
        for (final l in (await _list('/search/playlist', {'q': '$genre $year', 'limit': '4'})).take(4)) {
          for (final t in await _list('/playlist/${l['id']}/tracks', {'limit': '100'})) {
            final who = '${(t['artist'] as Map?)?['name'] ?? ''}';
            if (who.isNotEmpty && who != 'Various Artists') counts[who] = (counts[who] ?? 0) + 1;
          }
        }
      } catch (_) {} // the other years still count
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    final ranked = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final out = <String>[];
    final ask = ranked.take(40).toList();
    for (var i = 0; i < ask.length && out.length < 24; i += 4) {
      final some = ask.skip(i).take(4).toList();
      final ok = await Future.wait(some.map((n) async {
        if (dated.contains(n)) return true;
        try {
          return (await years(n)).any((y) => y >= from && y <= to);
        } catch (_) {
          return false;
        }
      }));
      for (var j = 0; j < some.length; j++) {
        if (ok[j]) out.add(some[j]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (out.isNotEmpty) {
      await prefs.setString(cacheKey, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'v': out}));
    }
    return out;
  }

  /// Everything by or with [name] that Deezer lists: their releases, newest
  /// first, then tracks they appear on, including remixes.
  static Future<List<ArtistTrack>> allTracks(String name) async {
    final artist = (await find(name)).artist;
    if (artist == null) return const [];
    final want = key('${artist['name']}');
    final out = <String, ArtistTrack>{};
    void add(Map t, [int year = 0]) {
      final by = '${(t['artist'] as Map?)?['name'] ?? artist['name']}';
      out.putIfAbsent(key('$by ${t['title']}'),
          () => (id: (t['id'] as num?)?.toInt() ?? 0, title: '${t['title']}', by: by, preview: '${t['preview'] ?? ''}', page: 'https://www.deezer.com/track/${t['id']}', year: year));
    }

    final albums = [...await _list('/artist/${artist['id']}/albums', {'limit': '100'})]
      ..sort((a, b) => '${b['release_date']}'.compareTo('${a['release_date']}'));
    // A few at a time, to stay inside Deezer's request limit.
    for (var i = 0; i < albums.length && i < 100; i += 5) {
      await Future.wait([
        for (final a in albums.skip(i).take(5))
          () async {
            try {
              for (final t in await _list('/album/${a['id']}/tracks', {'limit': '100'})) {
                add(t, yearOf('${a['release_date']}'));
              }
            } catch (_) {} // the other releases still list
          }(),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    // Their name in the title is a remix or a feature on someone else's.
    final safe = '${artist['name']}'.replaceAll('"', '');
    for (final q in ['artist:"$safe"', '$safe remix']) {
      for (final t in await _list('/search', {'q': q, 'limit': '100'})) {
        if (key('${(t['artist'] as Map?)?['name']}') == want || key('${t['title']}').contains(want)) add(t);
      }
    }
    return out.values.toList();
  }

  /// Where each of [count] names would like to be, from -1 to 1 each way, with
  /// number 0 in the middle. Linked names are drawn together and the rest
  /// push apart, so alike artists form groups.
  static List<Offset> cluster(int count, List<(int, int)> links) {
    // Start on a ring, so the same artists always give the same picture.
    final at = [
      for (var i = 0; i < count; i++) i == 0 ? Offset.zero : Offset(math.cos(i * 2.4), math.sin(i * 2.4)) * (1 + i / count),
    ];
    for (var step = 0; step < 300; step++) {
      final push = List<Offset>.filled(count, Offset.zero);
      for (var i = 0; i < count; i++) {
        for (var j = i + 1; j < count; j++) {
          final d = at[i] - at[j];
          final length = math.max(d.distance, 0.05);
          final away = d / length * (0.5 / length);
          push[i] += away;
          push[j] -= away;
        }
        push[i] -= at[i] * 0.35; // stops loose names drifting off
      }
      for (final (i, j) in links) {
        final d = at[i] - at[j];
        final pull = d * (d.distance * 1.2);
        push[i] -= pull;
        push[j] += pull;
      }
      final most = 0.2 * (1 - step / 300) + 0.005;
      for (var i = 1; i < count; i++) {
        final length = push[i].distance;
        if (length > 0) at[i] += push[i] / length * math.min(length, most);
      }
    }
    var wide = 0.001, tall = 0.001;
    for (final p in at) {
      wide = math.max(wide, p.dx.abs());
      tall = math.max(tall, p.dy.abs());
    }
    return [for (final p in at) Offset(p.dx / wide, p.dy / tall)];
  }

  /// The artist's tracks on Deezer, their own releases first (newest first)
  /// and then ones they appear on, as (title, preview link). Not cached: the
  /// links expire.
  static Future<List<(String, String)>> songs(String name, {int year = 0}) async {
    final artist = (await find(name)).artist;
    if (artist == null) return const [];
    final albums = [...await _list('/artist/${artist['id']}/albums', {'limit': '100'})]
      ..sort((a, b) => '${b['release_date']}'.compareTo('${a['release_date']}'));
    final out = <String, String>{};
    final wanted = year == 0 ? albums : [for (final a in albums) if (yearOf('${a['release_date']}') == year) a];
    for (final a in wanted.take(20)) {
      for (final t in await _list('/album/${a['id']}/tracks', {'limit': '50'})) {
        out.putIfAbsent('${t['title']}', () => '${t['preview'] ?? ''}');
      }
    }
    final want = key('${artist['name']}');
    // The search has no dates, so it only adds to "any year".
    for (final t in year != 0 ? const <Map>[] : await _list('/search', {'q': 'artist:"${'${artist['name']}'.replaceAll('"', '')}"', 'limit': '100'})) {
      if (key('${(t['artist'] as Map?)?['name']}') == want) out.putIfAbsent('${t['title']}', () => '${t['preview'] ?? ''}');
    }
    return [for (final e in out.entries) (e.key, e.value)];
  }

  /// A box for each size, the first in the middle of [area] and the rest on
  /// an outward spiral, none overlapping. With [wanted] (see [cluster]) each
  /// box goes as near its own place as it can. A box that cannot fit is null.
  static List<Rect?> layout(Size area, List<Size> sizes, [List<Offset>? wanted]) {
    final placed = <Rect>[];
    final out = <Rect?>[];
    final centre = area.center(Offset.zero);
    for (var i = 0; i < sizes.length; i++) {
      final s = sizes[i];
      final from = wanted == null
          ? centre
          : centre + Offset(wanted[i].dx * math.max(0, area.width - s.width) / 2, wanted[i].dy * math.max(0, area.height - s.height) / 2);
      // Stretched to the screen's shape, so a tall phone fills downwards.
      final squash = wanted == null ? math.min(1.0, area.width / area.height) : 1.0;
      Rect? spot;
      for (var t = 0.0; t < 160; t += 0.12) {
        final r = 5.0 * t;
        final at = from + Offset(math.cos(t) * r * squash, math.sin(t) * r);
        final box = Rect.fromCenter(center: at, width: s.width, height: s.height);
        if (box.left < 0 || box.top < 0 || box.right > area.width || box.bottom > area.height) continue;
        if (placed.any((p) => p.overlaps(box.inflate(3)))) continue;
        spot = box;
        break;
      }
      if (spot != null) placed.add(spot);
      out.add(spot);
    }
    return out;
  }
}
