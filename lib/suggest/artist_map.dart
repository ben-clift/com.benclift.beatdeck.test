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

  /// The artist as spelled by the source, and up to 24 like them, closest
  /// first. Null when the name is not found. Asked at most once a week.
  static Future<(String, List<String>)?> near(String name) async {
    final key = 'artist_map|${name.trim().toLowerCase()}';
    final prefs = await SharedPreferences.getInstance();
    try {
      final hit = jsonDecode(prefs.getString(key) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        return (hit['name'] as String, (hit['near'] as List).cast<String>());
      }
    } catch (_) {}
    final found = ((await _get(Uri.https('api.deezer.com', '/search/artist', {'q': name.trim(), 'limit': '1'})))['data'] as List?) ?? const [];
    if (found.isEmpty) return null;
    final artist = found.first as Map;
    final rel = ((await _get(Uri.https('api.deezer.com', '/artist/${artist['id']}/related', {'limit': '24'})))['data'] as List?) ?? const [];
    final out = ('${artist['name']}', [for (final a in rel) '${(a as Map)['name']}']);
    await prefs.setString(key, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'name': out.$1, 'near': out.$2}));
    return out;
  }

  /// The artist's own releases on Deezer, newest first, as (title, preview
  /// link). Not cached: the links expire.
  static Future<List<(String, String)>> songs(String name) async {
    final found = ((await _get(Uri.https('api.deezer.com', '/search/artist', {'q': name.trim(), 'limit': '1'})))['data'] as List?) ?? const [];
    if (found.isEmpty) return const [];
    final albums = [
      ...(((await _get(Uri.https('api.deezer.com', '/artist/${(found.first as Map)['id']}/albums', {'limit': '50'})))['data'] as List?) ?? const []).cast<Map>(),
    ]..sort((a, b) => '${b['release_date']}'.compareTo('${a['release_date']}'));
    final out = <String, String>{};
    for (final a in albums.take(8)) {
      final tracks = ((await _get(Uri.https('api.deezer.com', '/album/${a['id']}/tracks')))['data'] as List?) ?? const [];
      for (final t in tracks.cast<Map>()) {
        out.putIfAbsent('${t['title']}', () => '${t['preview'] ?? ''}');
      }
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
