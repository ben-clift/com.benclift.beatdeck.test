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

  /// A DJ plays new releases and recent ones: the chosen year and the two
  /// before it.
  static bool fitsYear(int released, int year) => released > 0 && released <= year && released >= year - 2;

  /// Tracks for [dj], shuffled. Empty when nothing is found. With a [year],
  /// only ones they might have played then: from playlists named for them and
  /// that year, or released around it.
  Future<List<Suggestion>> tracks(String dj, {int year = 0}) async {
    final name = dj.trim();
    if (name.isEmpty) return [];
    final prefs = await SharedPreferences.getInstance();
    var saved = <String, dynamic>{};
    try {
      saved = jsonDecode(prefs.getString(_key) ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    final cacheKey = year == 0 ? name.toLowerCase() : '${name.toLowerCase()}|$year';
    final hit = saved[cacheKey];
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

    // With a year: tracks still to be checked against their release date.
    final unchecked = <(int, String, String)>[];

    try {
      final pl = await _get('https://api.deezer.com/search/playlist?q=${Uri.encodeQueryComponent(name)}&limit=25');
      final lists = [
        for (final l in ((pl['data'] as List?) ?? const []).cast<Map>())
          if (namesDj('${l['title']}', name)) l,
      ];
      if (year != 0) lists.sort((a, b) => ('${b['title']}'.contains('$year') ? 1 : 0) - ('${a['title']}'.contains('$year') ? 1 : 0));
      for (final l in lists.take(5)) {
        final ofThatYear = year != 0 && '${l['title']}'.contains('$year');
        final tr = await _get('https://api.deezer.com/playlist/${l['id']}/tracks?limit=60');
        for (final t in ((tr['data'] as List?) ?? const []).cast<Map>()) {
          final artist = (t['artist'] as Map?)?['name']?.toString() ?? '';
          final title = t['title']?.toString() ?? '';
          if (year == 0 || ofThatYear) {
            add(artist, title);
          } else if (t['id'] is int) {
            unchecked.add((t['id'] as int, artist, title));
          }
        }
      }
    } catch (_) {}
    if (year == 0) {
      for (final t in await SuggestService().styleTracks(name)) {
        add(t.artist, t.title);
      }
    } else {
      unchecked.shuffle();
      for (var i = 0; i < unchecked.length && i < 90 && out.length < 24; i += 6) {
        await Future.wait(unchecked.skip(i).take(6).map((r) async {
          try {
            final tr = await _get('https://api.deezer.com/track/${r.$1}');
            if (fitsYear(SuggestService.yearOf(tr as Map), year)) add(r.$2, r.$3);
          } catch (_) {}
        }));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }

    if (out.isNotEmpty) {
      saved[cacheKey] = {
        'at': now,
        't': [for (final s in out) [s.artist, s.title]],
      };
      await prefs.setString(_key, jsonEncode(saved));
    }
    return out..shuffle();
  }
}
