import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Artists like a given one (Deezer's "related artists"), and where to put
/// their names so the closest sit nearest the middle.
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

  /// The artist's tracks on Deezer, their own releases first (newest first)
  /// and then ones they appear on, as (title, preview link). Not cached: the
  /// links expire.
  static Future<List<(String, String)>> songs(String name) async {
    final artist = (await find(name)).artist;
    if (artist == null) return const [];
    final albums = [...await _list('/artist/${artist['id']}/albums', {'limit': '100'})]
      ..sort((a, b) => '${b['release_date']}'.compareTo('${a['release_date']}'));
    final out = <String, String>{};
    for (final a in albums.take(20)) {
      for (final t in await _list('/album/${a['id']}/tracks', {'limit': '50'})) {
        out.putIfAbsent('${t['title']}', () => '${t['preview'] ?? ''}');
      }
    }
    final want = key('${artist['name']}');
    for (final t in await _list('/search', {'q': 'artist:"${'${artist['name']}'.replaceAll('"', '')}"', 'limit': '100'})) {
      if (key('${(t['artist'] as Map?)?['name']}') == want) out.putIfAbsent('${t['title']}', () => '${t['preview'] ?? ''}');
    }
    return [for (final e in out.entries) (e.key, e.value)];
  }

  /// A box for each size, the first in the middle of [area] and the rest on
  /// an outward spiral, none overlapping. A box that cannot fit is null.
  static List<Rect?> layout(Size area, List<Size> sizes) {
    final placed = <Rect>[];
    final out = <Rect?>[];
    final centre = area.center(Offset.zero);
    for (final s in sizes) {
      Rect? spot;
      for (var t = 0.0; t < 160; t += 0.12) {
        final r = 5.0 * t;
        // Stretched to the screen's shape, so a tall phone fills downwards.
        final at = centre + Offset(math.cos(t) * r * math.min(1.0, area.width / area.height), math.sin(t) * r);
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
