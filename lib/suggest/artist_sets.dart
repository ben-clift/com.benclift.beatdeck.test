import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sidedeck/suggest/artist_map.dart';

/// A DJ set found online.
class DjSet {
  const DjSet({required this.title, required this.by, required this.seconds, required this.source, required this.page, this.stream = '', this.download = ''});

  final String title;
  final String by; // who posted it
  final int seconds; // 0 when unknown
  final String source;
  final String page; // its web page
  final String stream; // plays in the app when not empty
  final String download; // only when the site and uploader allow it
}

/// DJ sets by or featuring an artist, and what tells a remix from a track.
class ArtistSets {
  static const _app = 'app_name=BeatDeck';
  static const minSetSeconds = 20 * 60;

  static Future<dynamic> _get(Uri url) async {
    final r = await http.get(url).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// True when [title] or [by] names the artist.
  static bool names(String artist, String title, String by) {
    final want = ArtistMap.key(artist);
    return want.length >= 3 && (ArtistMap.key(title).contains(want) || ArtistMap.key(by).contains(want));
  }

  static bool isRemix(String title) => RegExp(r'\b(remix|remixed|rmx|re-?work|re-?edit|edit|bootleg|vip|dub mix)\b', caseSensitive: false).hasMatch(title);

  static List<DjSet> fromAudius(String artist, List<dynamic> tracks) => [
        for (final t in tracks.cast<Map>())
          if (((t['duration'] as num?) ?? 0) >= minSetSeconds &&
              t['is_streamable'] != false &&
              names(artist, '${t['title']}', '${(t['user'] as Map?)?['name']}'))
            DjSet(
              title: '${t['title']}',
              by: '${(t['user'] as Map?)?['name'] ?? ''}',
              seconds: (t['duration'] as num).toInt(),
              source: 'Audius',
              page: 'https://audius.co${t['permalink']}',
              stream: 'https://api.audius.co/v1/tracks/${t['id']}/stream?$_app',
              download: t['is_downloadable'] == true ? 'https://api.audius.co/v1/tracks/${t['id']}/download?$_app' : '',
            ),
      ];

  static List<DjSet> fromHearThis(String artist, List<dynamic> tracks) => [
        for (final t in tracks.cast<Map>())
          if (seconds(t['duration']) >= minSetSeconds &&
              '${t['stream_url'] ?? ''}'.startsWith('https') &&
              names(artist, '${t['title']}', '${(t['user'] as Map?)?['username']}'))
            DjSet(
              title: '${t['title']}',
              by: '${(t['user'] as Map?)?['username'] ?? ''}',
              seconds: seconds(t['duration']),
              source: 'hearthis.at',
              page: '${t['permalink_url']}',
              stream: '${t['stream_url']}',
              download: '${t['downloadable']}' == '1' ? '${t['download_url'] ?? ''}' : '',
            ),
      ];

  /// Mixcloud gives no audio to other apps, so these open on Mixcloud.
  static List<DjSet> fromMixcloud(String artist, List<dynamic> casts) => [
        for (final t in casts.cast<Map>())
          if (seconds(t['audio_length']) >= minSetSeconds && names(artist, '${t['name']}', '${(t['user'] as Map?)?['name']}'))
            DjSet(
              title: '${t['name']}',
              by: '${(t['user'] as Map?)?['name'] ?? ''}',
              seconds: seconds(t['audio_length']),
              source: 'Mixcloud',
              page: '${t['url']}',
            ),
      ];

  /// The longest MP3 of an Internet Archive item, when it is long enough.
  static DjSet? fromArchive(String artist, String id, String title, String by, List<dynamic> files) {
    String? best;
    var length = 0;
    for (final f in files.cast<Map>()) {
      final name = '${f['name']}';
      if (!name.toLowerCase().endsWith('.mp3') || seconds(f['length']) <= length) continue;
      best = name;
      length = seconds(f['length']);
    }
    if (best == null || length < minSetSeconds || !names(artist, title, by)) return null;
    final url = 'https://archive.org/download/$id/${best.split('/').map(Uri.encodeComponent).join('/')}';
    return DjSet(title: title, by: by, seconds: length, source: 'Internet Archive', page: 'https://archive.org/details/$id', stream: url, download: url);
  }

  /// A length given as seconds or as h:mm:ss.
  static int seconds(Object? value) {
    var total = 0.0;
    for (final part in '${value ?? ''}'.split(':')) {
      total = total * 60 + (double.tryParse(part) ?? 0);
    }
    return total.round();
  }

  static Future<List<DjSet>> _hearThis(String artist) async {
    final got = await _get(Uri.https('api-v2.hearthis.at', '/search', {'t': artist, 'page': '1', 'count': '20'}));
    return fromHearThis(artist, got is List ? got : const []);
  }

  static Future<List<DjSet>> _mixcloud(String artist) async {
    final got = await _get(Uri.https('api.mixcloud.com', '/search/', {'q': artist, 'type': 'cloudcast', 'limit': '20'}));
    return fromMixcloud(artist, (got['data'] as List?) ?? const []);
  }

  static Future<List<DjSet>> _archive(String artist) async {
    final got = await _get(Uri.https('archive.org', '/advancedsearch.php', {
      'q': 'title:("${artist.replaceAll('"', '')}") AND mediatype:audio',
      'fl[]': ['identifier', 'title', 'creator'],
      'sort[]': 'downloads desc',
      'rows': '10',
      'output': 'json',
    }));
    final docs = ((got['response'] as Map?)?['docs'] as List?) ?? const [];
    final sets = await Future.wait([
      for (final d in docs.cast<Map>())
        () async {
          try {
            final meta = await _get(Uri.https('archive.org', '/metadata/${d['identifier']}'));
            return fromArchive(artist, '${d['identifier']}', '${d['title']}', '${d['creator'] ?? 'Internet Archive'}', (meta['files'] as List?) ?? const []);
          } catch (_) {
            return null;
          }
        }(),
    ]);
    return sets.whereType<DjSet>().toList();
  }

  static Future<List<DjSet>> _audius(String artist) async {
    final got = await _get(Uri.https('api.audius.co', '/v1/tracks/search', {'query': artist, 'app_name': 'BeatDeck'}));
    return fromAudius(artist, (got['data'] as List?) ?? const []);
  }

  /// Sets from every source that answers: the ones that play in the app first,
  /// taking each source's best matches in turn.
  static Future<List<DjSet>> find(String artist) async {
    final got = await Future.wait([
      for (final source in [_hearThis(artist), _archive(artist), _audius(artist), _mixcloud(artist)])
        source.catchError((_) => <DjSet>[]),
    ]);
    final turns = [
      for (var i = 0; got.any((l) => i < l.length); i++)
        for (final l in got)
          if (i < l.length) l[i],
    ];
    return [...turns.where((s) => s.stream.isNotEmpty), ...turns.where((s) => s.stream.isEmpty)];
  }

  /// Search pages on the big set sites, for what cannot be listed here.
  static List<(String, String)> searches(String artist) {
    final q = Uri.encodeQueryComponent(artist);
    return [
      ('Mixcloud', 'https://www.mixcloud.com/search/?q=$q'),
      ('SoundCloud', 'https://soundcloud.com/search?q=$q%20dj%20set'),
      ('YouTube', 'https://www.youtube.com/results?search_query=$q+dj+set'),
    ];
  }
}
