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

  static Future<List<DjSet>> _audius(String artist) async {
    final got = await _get(Uri.https('api.audius.co', '/v1/tracks/search', {'query': artist, 'app_name': 'BeatDeck'}));
    return fromAudius(artist, (got['data'] as List?) ?? const []);
  }

  /// Sets from every source that answers, longest first.
  static Future<List<DjSet>> find(String artist) async {
    final got = await Future.wait([
      for (final source in [_audius(artist)]) source.catchError((_) => <DjSet>[]),
    ]);
    return [for (final l in got) ...l]..sort((a, b) => b.seconds.compareTo(a.seconds));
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
