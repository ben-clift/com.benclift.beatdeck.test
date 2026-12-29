import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/suggest/dj_picks.dart';

/// One track on a label's release.
typedef LabelTrack = ({String artist, String title, String date});

/// Record label research. A label's artists and tracks come from MusicBrainz
/// (the open music database); the labels an artist releases on come from
/// Deezer. Each name is looked up at most once a week.
class LabelPicks {
  static const _ua = {'User-Agent': 'BeatDeck/1.0 (personal DJ app)'};
  static const _key = 'label_picks_v1';

  /// Tries again twice: MusicBrainz drops requests when it is busy.
  Future<dynamic> _get(Uri url) async {
    for (var tries = 1;; tries++) {
      try {
        final r = await http.get(url, headers: _ua).timeout(const Duration(seconds: 20));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        return jsonDecode(utf8.decode(r.bodyBytes));
      } catch (_) {
        if (tries >= 3) rethrow;
        await Future<void>.delayed(Duration(seconds: 2 * tries));
      }
    }
  }

  /// The label's artists, the ones with the most tracks first.
  static List<String> artistsOf(List<LabelTrack> tracks) {
    final count = <String, int>{};
    for (final t in tracks) {
      if (t.artist.isEmpty || t.artist == 'Various Artists') continue;
      count[t.artist] = (count[t.artist] ?? 0) + 1;
    }
    return count.keys.toList()
      ..sort((a, b) {
        final c = count[b]!.compareTo(count[a]!);
        return c != 0 ? c : a.toLowerCase().compareTo(b.toLowerCase());
      });
  }

  Future<Map<String, dynamic>> _saved() async {
    try {
      return jsonDecode((await SharedPreferences.getInstance()).getString(_key) ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Keeps [value] for a week under [key].
  Future<void> _keep(String key, Object value) async {
    final all = await _saved();
    all[key] = {'at': DateTime.now().millisecondsSinceEpoch, 'v': value};
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(all));
  }

  Future<dynamic> _kept(String key) async {
    final hit = (await _saved())[key];
    if (hit is Map && DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
      return hit['v'];
    }
    return null;
  }

  /// Tracks released on [label], newest first. Empty when it is not found.
  Future<List<LabelTrack>> tracks(String label) async {
    final name = label.trim();
    if (name.isEmpty) return [];
    final key = 'l|${name.toLowerCase()}';
    final old = await _kept(key);
    if (old is List) return [for (final t in old) (artist: t[0] as String, title: t[1] as String, date: t[2] as String)];

    final found = await _get(Uri.https('musicbrainz.org', '/ws/2/label/',
        {'query': 'label:"${name.replaceAll('"', '')}"', 'fmt': 'json', 'limit': '5'}));
    final labels = ((found['labels'] as List?) ?? const []).cast<Map>().where((l) => DjPicks.namesDj('${l['name']}', name)).toList();
    if (labels.isEmpty) return [];
    // An exact name wins over one that only contains it.
    final best = labels.firstWhere((l) => '${l['name']}'.toLowerCase() == name.toLowerCase(), orElse: () => labels.first);

    final out = <LabelTrack>[];
    final seen = <String>{};
    for (var offset = 0; offset < 300; offset += 100) {
      // MusicBrainz asks for no more than one request a second.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final page = await _get(Uri.https('musicbrainz.org', '/ws/2/release', {
        'label': '${best['id']}',
        'inc': 'artist-credits+recordings',
        'fmt': 'json',
        'limit': '100',
        'offset': '$offset',
      }));
      final releases = ((page['releases'] as List?) ?? const []).cast<Map>();
      for (final r in releases) {
        for (final m in ((r['media'] as List?) ?? const []).cast<Map>()) {
          for (final t in ((m['tracks'] as List?) ?? const []).cast<Map>()) {
            final credit = ((t['artist-credit'] ?? r['artist-credit']) as List?) ?? const [];
            final artist = credit.isEmpty ? '' : '${(credit.first as Map)['name']}';
            final title = '${t['title']}';
            if (artist.isEmpty || !seen.add('${artist.toLowerCase()}|${title.toLowerCase()}')) continue;
            out.add((artist: artist, title: title, date: '${r['date'] ?? ''}'));
          }
        }
      }
      if (releases.length < 100) break;
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    if (out.isNotEmpty) await _keep(key, [for (final t in out) [t.artist, t.title, t.date]]);
    return out;
  }

  /// The labels [artist] releases on, most used first.
  Future<List<String>> labelsOf(String artist) async {
    final name = artist.trim();
    if (name.isEmpty) return [];
    final key = 'a|${name.toLowerCase()}';
    final old = await _kept(key);
    if (old is List) return old.cast<String>();
    try {
      final s = await _get(Uri.https('api.deezer.com', '/search/artist', {'q': name, 'limit': '1'}));
      final data = (s['data'] as List?) ?? const [];
      if (data.isEmpty || !DjPicks.namesDj('${(data.first as Map)['name']}', name)) return [];
      final albums = await _get(Uri.https('api.deezer.com', '/artist/${(data.first as Map)['id']}/albums', {'limit': '40'}));
      final count = <String, int>{};
      for (final a in ((albums['data'] as List?) ?? const []).cast<Map>().take(15)) {
        try {
          final full = await _get(Uri.https('api.deezer.com', '/album/${a['id']}'));
          final l = '${full['label'] ?? ''}'.trim();
          if (l.isNotEmpty) count[l] = (count[l] ?? 0) + 1;
        } catch (_) {}
      }
      final out = count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
      final top = out.take(4).toList();
      if (top.isNotEmpty) await _keep(key, top);
      return top;
    } catch (_) {
      return [];
    }
  }
}
