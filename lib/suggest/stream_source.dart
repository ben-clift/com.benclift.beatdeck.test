import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sidedeck/state/set_playlist.dart';

/// Where a suggested track can be heard without downloading it: the whole
/// track from Audius (artists upload there for free streaming) when it is
/// there, and Deezer's 30-second preview.
class StreamSource {
  static const _ua = {'User-Agent': 'BeatDeck/1.0 (personal DJ app)'};

  static Future<dynamic> _get(Uri url) async {
    final r = await http.get(url, headers: _ua).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  static Future<({String? full, String? preview})> find(String artist, String title) async {
    final q = '$artist $title';
    String? full, preview;
    try {
      final r = await _get(Uri.https('api.audius.co', '/v1/tracks/search', {'query': q, 'app_name': 'BeatDeck'}));
      for (final t in ((r['data'] as List?) ?? const []).cast<Map>()) {
        if (SetPlaylist.isSameTrack(artist, title, '${(t['user'] as Map?)?['name']} ${t['title']}')) {
          full = Uri.https('api.audius.co', '/v1/tracks/${t['id']}/stream', {'app_name': 'BeatDeck'}).toString();
          break;
        }
      }
    } catch (_) {}
    try {
      final r = await _get(Uri.https('api.deezer.com', '/search', {'q': q, 'limit': '5'}));
      for (final t in ((r['data'] as List?) ?? const []).cast<Map>()) {
        final url = t['preview'];
        if (url is String && url.startsWith('https') && SetPlaylist.isSameTrack(artist, title, '${(t['artist'] as Map?)?['name']} ${t['title']}')) {
          preview = url;
          break;
        }
      }
    } catch (_) {}
    return (full: full, preview: preview);
  }
}
