import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/suggest/suggest_service.dart';

/// "What would this DJ play?": tracks from public Deezer playlists named after
/// them (their sets and selections), topped up with music like their own.
/// Each name is looked up at most once a week.
class DjPicks {
  static const _key = 'dj_picks_v1';
  static const _ua = {'User-Agent': 'BeatDeck/1.0 (personal DJ app)'};

  /// True when the playlist [title] carries every word of the DJ's name, as
  /// whole words.
  static bool namesDj(String title, String dj) {
    List<String> words(String s) =>
        s.toLowerCase().split(RegExp(r'[^a-z0-9\u00c0-\u024f]+')).where((w) => w.isNotEmpty).toList();
    final have = ' ${words(title).join(' ')} ';
    final want = words(dj).join(' ');
    return want.isNotEmpty && have.contains(' $want ');
  }

  Future<dynamic> _get(String url) async {
    final r = await http.get(Uri.parse(url), headers: _ua).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// Tracks for [dj], shuffled. Empty when nothing is found.
  Future<List<Suggestion>> tracks(String dj) async {
    final name = dj.trim();
    if (name.isEmpty) return [];
    final prefs = await SharedPreferences.getInstance();
    var saved = <String, dynamic>{};
    try {
      saved = jsonDecode(prefs.getString(_key) ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    final hit = saved[name.toLowerCase()];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (hit is Map && now - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
      return [
        for (final t in (hit['t'] as List)) Suggestion(t[0] as String, t[1] as String, 0, 'Like $name'),
      ]..shuffle();
    }

    final out = <Suggestion>[];
    final seen = <String>{};
    void add(String a, String t) {
      if (a.isEmpty || t.isEmpty) return;
      if (seen.add('${a.toLowerCase()}|${t.toLowerCase()}')) out.add(Suggestion(a, t, 0, 'Like $name'));
    }

    try {
      final pl = await _get('https://api.deezer.com/search/playlist?q=${Uri.encodeQueryComponent(name)}&limit=25');
      final lists = [
        for (final l in ((pl['data'] as List?) ?? const []).cast<Map>())
          if (namesDj('${l['title']}', name)) l,
      ];
      for (final l in lists.take(5)) {
        final tr = await _get('https://api.deezer.com/playlist/${l['id']}/tracks?limit=60');
        for (final t in ((tr['data'] as List?) ?? const []).cast<Map>()) {
          add((t['artist'] as Map?)?['name']?.toString() ?? '', t['title']?.toString() ?? '');
        }
      }
    } catch (_) {}
    for (final t in await SuggestService().styleTracks(name)) {
      add(t.artist, t.title);
    }

    if (out.isNotEmpty) {
      saved[name.toLowerCase()] = {
        'at': now,
        't': [for (final s in out) [s.artist, s.title]],
      };
      await prefs.setString(_key, jsonEncode(saved));
    }
    return out..shuffle();
  }
}
