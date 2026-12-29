import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Where the set was when the app closed: the track, how far into it, and what
/// was coming next.
class LastPlay {
  const LastPlay(this.path, this.position, this.next);

  final String path;
  final double position;
  final List<String> next;

  static const _key = 'last_play_v1';

  String encode() => jsonEncode({'path': path, 'at': position, 'next': next});

  static LastPlay? decode(String? raw) {
    try {
      final m = jsonDecode(raw!) as Map;
      return LastPlay(m['path'] as String, (m['at'] as num).toDouble(), (m['next'] as List).cast<String>());
    } catch (_) {
      return null;
    }
  }

  /// Where to start from: a track that was nearly over starts a little
  /// earlier, so it does not mix away at once.
  double resumeAt(double duration) {
    final latest = duration > 60 ? duration - 45 : 0.0;
    return position.clamp(0.0, latest).toDouble();
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(_key, encode());

  static Future<LastPlay?> load() async => decode((await SharedPreferences.getInstance()).getString(_key));
}
