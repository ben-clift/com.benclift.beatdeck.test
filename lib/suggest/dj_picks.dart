import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/genres.dart';
import 'package:sidedeck/suggest/suggest_service.dart';

/// "What would this DJ play?": public Deezer playlists named after them, their
/// own tracks and remixes, the artists they return to and the genres they are
/// known for. Each name is looked up at most once a week.
class DjPicks {
  static const _key = 'dj_picks_v2';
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

  /// A DJ plays new releases and recent ones: [year] and back to [from], or
  /// the two years before it when no [from] is given.
  static bool fitsYear(int released, int year, [int from = 0]) =>
      released > 0 && released <= year && released >= (from > 0 ? from : year - 2);

  /// Orders candidates by how strong the evidence is: [seen] pairs a track
  /// ("artist", "title") with a weight, once per place it turned up. Equal
  /// scores are shuffled so each search can differ.
  static List<(String, String)> rank(List<((String, String), double)> seen, {math.Random? random}) {
    final score = <String, double>{};
    final track = <String, (String, String)>{};
    for (final (t, w) in seen) {
      if (t.$1.isEmpty || t.$2.isEmpty) continue;
      final k = '${t.$1.toLowerCase()}|${t.$2.toLowerCase()}';
      score[k] = (score[k] ?? 0) + w;
      track.putIfAbsent(k, () => t);
    }
    final keys = score.keys.toList()..shuffle(random);
    final at = {for (var i = 0; i < keys.length; i++) keys[i]: i};
    keys.sort((a, b) {
      final c = score[b]!.compareTo(score[a]!);
      return c != 0 ? c : at[a]!.compareTo(at[b]!);
    });
    return [for (final k in keys) track[k]!];
  }

  /// The genres the app knows that MusicBrainz tags this artist with, most
  /// used first.
  Future<List<String>> _styles(String name) async {
    try {
      final q = Uri.encodeQueryComponent('artist:"${name.replaceAll('"', '')}"');
      final r = await _get('https://musicbrainz.org/ws/2/artist/?query=$q&fmt=json&limit=1');
      final found = (r['artists'] as List?) ?? const [];
      if (found.isEmpty || !namesDj('${(found.first as Map)['name']}', name)) return const [];
      final tags = (((found.first as Map)['tags'] as List?) ?? const []).cast<Map>().toList()
        ..sort((a, b) => ((b['count'] as num?) ?? 0).compareTo((a['count'] as num?) ?? 0));
      final known = {for (final g in genreGroups) for (final i in g.$2) i.name};
      return [
        for (final t in tags)
          if (known.contains('${t['name']}'.toLowerCase())) '${t['name']}'.toLowerCase(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The DJ's own tracks and remixes are 3 of every 10 in a set; related
  /// producers are the other 7. Mixes them in that pattern and stops when the
  /// side whose turn it is runs out, so the split holds.
  static List<T> blend<T>(List<T> own, List<T> related) {
    final out = <T>[];
    var o = 0, r = 0;
    while (true) {
      final turn = const {1, 4, 7}.contains(out.length % 10);
      if (turn ? o >= own.length : r >= related.length) return out;
      out.add(turn ? own[o++] : related[r++]);
    }
  }

  /// True when the track is by the DJ, or is their remix.
  static bool isTheirs(String artist, String title, String dj) => namesDj(artist, dj) || namesDj(title, dj);

  /// The last year of the DJ's era: the chosen year, else just after the
  /// middle of their release years. 0 when neither is known.
  static int eraEnd(int year, List<int> released) {
    if (year != 0) return year;
    final known = released.where((y) => y > 0).toList()..sort();
    return known.isEmpty ? 0 : known[known.length ~/ 2] + 1;
  }

  /// What [dj] made ([own]) and what producers like them made ([related]), both
  /// from the years [from] to [to] (0 when the era is not known). Looked up at
  /// most once a week.
  Future<({List<Suggestion> own, List<Suggestion> related, int from, int to})> split(String dj, {int year = 0, int from = 0}) async {
    final name = dj.trim();
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = 'dj_split_v1|${name.toLowerCase()}|$year${from > 0 ? '|$from' : ''}';
    List<Suggestion> read(dynamic l) => [for (final t in (l as List)) Suggestion(t[0] as String, t[1] as String, 0, 'Like $name')];
    try {
      final hit = jsonDecode(prefs.getString(cacheKey) ?? '') as Map;
      if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
        final to = hit['to'] as int;
        return (own: read(hit['own']), related: read(hit['rel']), from: from > 0 ? from : (to == 0 ? 0 : to - 2), to: to);
      }
    } catch (_) {}

    List<Map> data(dynamic r) => ((r['data'] as List?) ?? const []).cast<Map>().toList();
    final seen = <String>{};
    final own = <Suggestion>[], related = <Suggestion>[];
    void add(List<Suggestion> to, String artist, String title) {
      if (artist.isEmpty || title.isEmpty || !seen.add('${artist.toLowerCase()}|${title.toLowerCase()}')) return;
      to.add(Suggestion(artist, title, 0, 'Like $name'));
    }

    var end = year;
    // Tracks from one artist's releases of the era, remixes first.
    Future<List<String>> releases(Object? id, List<Map> albums, int most) async {
      final titles = <String>[];
      for (final a in albums.where((a) => end == 0 || fitsYear(SuggestService.yearOf(a), end, from)).take(most)) {
        for (final t in data(await _get('https://api.deezer.com/album/${a['id']}/tracks?limit=50'))) {
          titles.add('${t['title']}');
        }
      }
      return [...titles.where((t) => t.toLowerCase().contains('remix')), ...titles.where((t) => !t.toLowerCase().contains('remix'))];
    }

    final artist = (await ArtistMap.find(name)).artist;
    if (artist != null) {
      final albums = data(await _get('https://api.deezer.com/artist/${artist['id']}/albums?limit=100'));
      end = eraEnd(year, [for (final a in albums) SuggestService.yearOf(a)]);
      for (final t in await releases(artist['id'], albums, 15)) {
        add(own, '${artist['name']}', t);
      }
      // Their remixes of other people.
      try {
        var checked = 0;
        for (final t in data(await _get('https://api.deezer.com/search?q=${Uri.encodeQueryComponent('$name remix')}&limit=50'))) {
          if (!namesDj('${t['title']}', name) || checked >= 30) continue;
          checked++;
          if (end != 0 && !fitsYear(SuggestService.yearOf(await _get('https://api.deezer.com/track/${t['id']}') as Map), end, from)) continue;
          add(own, '${(t['artist'] as Map?)?['name']}', '${t['title']}');
        }
      } catch (_) {}
      // Related producers, taken in turns so no one of them fills the set.
      try {
        final each = <List<(String, String)>>[];
        for (final a in data(await _get('https://api.deezer.com/artist/${artist['id']}/related?limit=14'))) {
          try {
            final theirs = data(await _get('https://api.deezer.com/artist/${a['id']}/albums?limit=60'));
            each.add([for (final t in (await releases(a['id'], theirs, 3)).take(5)) ('${a['name']}', t)]);
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        for (var i = 0; i < 5; i++) {
          for (final list in each) {
            if (i < list.length) add(related, list[i].$1, list[i].$2);
          }
        }
      } catch (_) {}
    }
    // What their playlists of the era hold, which also covers a DJ with no releases.
    for (final s in await tracks(name, year: end, from: from)) {
      add(isTheirs(s.artist, s.title, name) ? own : related, s.artist, s.title);
    }

    if (own.isNotEmpty || related.isNotEmpty) {
      List<List<String>> pairs(List<Suggestion> l) => [for (final s in l) [s.artist, s.title]];
      await prefs.setString(cacheKey,
          jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'to': end, 'own': pairs(own), 'rel': pairs(related)}));
    }
    return (own: own, related: related, from: from > 0 ? from : (end == 0 ? 0 : end - 2), to: end);
  }

  /// Tracks for [dj], best evidence first. Empty when nothing is found. With a
  /// [year], only ones they might have played then: from playlists named for
  /// them and that year, or released around it.
  Future<List<Suggestion>> tracks(String dj, {int year = 0, int from = 0}) async {
    final name = dj.trim();
    if (name.isEmpty) return [];
    final prefs = await SharedPreferences.getInstance();
    var saved = <String, dynamic>{};
    try {
      saved = jsonDecode(prefs.getString(_key) ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    final cacheKey = year == 0 ? name.toLowerCase() : '${name.toLowerCase()}|$year${from > 0 ? '|$from' : ''}';
    final hit = saved[cacheKey];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (hit is Map && now - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) {
      return [for (final t in (hit['t'] as List)) Suggestion(t[0] as String, t[1] as String, 0, 'Like $name')];
    }

    final seen = <((String, String), double)>[];
    // Tracks from that year's playlists need no release-date check.
    final dated = <String>{};
    final ids = <String, int>{};
    final artists = <int, int>{}; // artist id -> times in their playlists
    String key(String a, String t) => '${a.toLowerCase()}|${t.toLowerCase()}';
    void add(Map t, double weight, {bool ofThatYear = false}) {
      final a = (t['artist'] as Map?)?['name']?.toString() ?? '';
      final title = t['title']?.toString() ?? '';
      seen.add(((a, title), weight));
      if (ofThatYear) dated.add(key(a, title));
      if (t['id'] is int) ids.putIfAbsent(key(a, title), () => t['id'] as int);
    }

    List<Map> data(dynamic r) => ((r['data'] as List?) ?? const []).cast<Map>().toList();

    // 1. Their sets and selections: a track in several of them counts more.
    try {
      final found = data(await _get('https://api.deezer.com/search/playlist?q=${Uri.encodeQueryComponent(name)}&limit=50'));
      final lists = [
        for (final l in found)
          if (namesDj('${l['title']}', name) && ((l['nb_tracks'] as num?) ?? 0) >= 8) l,
      ];
      bool ofYear(Map l) =>
          year != 0 && [for (var y = from > 0 ? from : year; y <= year; y++) y].any((y) => '${l['title']}'.contains('$y'));
      lists.sort((a, b) => (ofYear(b) ? 1 : 0) - (ofYear(a) ? 1 : 0));
      for (final l in lists.take(12)) {
        try {
          for (final t in data(await _get('https://api.deezer.com/playlist/${l['id']}/tracks?limit=100'))) {
            add(t, ofYear(l) ? 5 : 3, ofThatYear: ofYear(l));
            final id = (t['artist'] as Map?)?['id'];
            if (id is int && !namesDj('${(t['artist'] as Map)['name']}', name)) artists[id] = (artists[id] ?? 0) + 1;
          }
        } catch (_) {}
      }
    } catch (_) {}
    // 2. Their own tracks and remixes.
    try {
      for (final t in data(await _get('https://api.deezer.com/search?q=${Uri.encodeQueryComponent(name)}&limit=50'))) {
        final by = (t['artist'] as Map?)?['name']?.toString() ?? '';
        if (namesDj(by, name) || namesDj('${t['title']}', name)) add(t, 2);
      }
    } catch (_) {}
    // 3. The artists they keep coming back to.
    final regulars = artists.entries.where((e) => e.value >= 3).toList()..sort((a, b) => b.value.compareTo(a.value));
    for (final e in regulars.take(6)) {
      try {
        for (final t in data(await _get('https://api.deezer.com/artist/${e.key}/top?limit=10'))) {
          add(t, 1);
        }
      } catch (_) {}
    }
    // 4. The genres they are known for, when there is not much else.
    if (seen.length < 60) {
      for (final g in (await _styles(name)).take(2)) {
        for (final s in await SuggestService().underground(g, want: 10)) {
          seen.add(((s.artist, s.title), 0.6));
        }
      }
    }
    // 5. Music like theirs, as a last top-up.
    for (final t in await SuggestService().styleTracks(name)) {
      seen.add(((t.artist, t.title), 0.5));
    }

    var best = rank(seen);
    if (year != 0) {
      final kept = <(String, String)>[];
      var checked = 0;
      for (var i = 0; i < best.length && kept.length < 40 && checked < 120; i += 6) {
        final some = best.skip(i).take(6).toList();
        final ok = await Future.wait(some.map((t) async {
          final k = key(t.$1, t.$2);
          if (dated.contains(k)) return true;
          final id = ids[k];
          if (id == null) return false;
          checked++;
          try {
            return fitsYear(SuggestService.yearOf(await _get('https://api.deezer.com/track/$id') as Map), year, from);
          } catch (_) {
            return false;
          }
        }));
        for (var j = 0; j < some.length; j++) {
          if (ok[j]) kept.add(some[j]);
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      best = kept;
    }

    final out = [for (final t in best.take(120)) Suggestion(t.$1, t.$2, 0, 'Like $name')];
    if (out.isNotEmpty) {
      saved[cacheKey] = {
        'at': now,
        't': [for (final s in out) [s.artist, s.title]],
      };
      await prefs.setString(_key, jsonEncode(saved));
    }
    return out;
  }
}
