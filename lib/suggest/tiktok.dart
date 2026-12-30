import 'dart:convert';

import 'package:http/http.dart' as http;

/// The tune behind a TikTok post. [original] means the poster's own sound,
/// which has no song name to search for.
class TikTokTune {
  const TikTokTune({required this.title, required this.artist, required this.original, required this.caption});

  final String title, artist, caption;
  final bool original;
}

class TikTok {
  /// Reads the music details TikTok puts in a video's page. Null when they
  /// are not there.
  static TikTokTune? parse(String html) {
    final m = RegExp(r'<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>(.*?)</script>', dotAll: true).firstMatch(html);
    if (m == null) return null;
    try {
      final item = (jsonDecode(m.group(1)!) as Map)['__DEFAULT_SCOPE__']['webapp.video-detail']['itemInfo']['itemStruct'] as Map;
      final music = item['music'] as Map;
      final title = '${music['title'] ?? ''}'.trim();
      if (title.isEmpty) return null;
      return TikTokTune(
        title: title,
        artist: '${music['authorName'] ?? ''}'.trim(),
        // The flag is not always set, so the usual name for it counts too.
        original: music['original'] == true || title.toLowerCase().startsWith('original sound'),
        caption: '${item['desc'] ?? ''}'.trim(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches the post behind [link] (short share links redirect to it).
  static Future<TikTokTune?> read(String link) async {
    final url = Uri.parse(link);
    if (url.host != 'tiktok.com' && !url.host.endsWith('.tiktok.com')) return null;
    final r = await http.get(url, headers: const {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
    }).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return null;
    return parse(utf8.decode(r.bodyBytes, allowMalformed: true));
  }

  /// The page of posts for a genre, e.g. "Drum & bass" gives tag/drumandbass.
  static String tagPage(String genre) {
    final tag = genre.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z0-9]'), '');
    return tag.isEmpty ? 'https://www.tiktok.com/tag/newmusic' : 'https://www.tiktok.com/tag/$tag';
  }
}
