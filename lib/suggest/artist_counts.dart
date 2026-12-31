import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// How many times each artist has been chosen on the artist map.
class ArtistCounts {
  static const _key = 'artist_picks_v1';

  /// Lower-case name -> (name as shown, times chosen).
  final Map<String, (String, int)> _picks = {};

  int of(String name) => _picks[name.toLowerCase()]?.$2 ?? 0;

  /// The most chosen, most first.
  List<(String, int)> top([int n = 12]) {
    final all = _picks.values.toList()
      ..sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    return all.take(n).toList();
  }

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      for (final e in (jsonDecode(raw) as Map).entries) {
        final v = e.value as List;
        _picks[e.key as String] = (v[0] as String, (v[1] as num).toInt());
      }
    } catch (_) {}
  }

  Future<void> add(String name) async {
    _picks[name.toLowerCase()] = (name, of(name) + 1);
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode({for (final e in _picks.entries) e.key: [e.value.$1, e.value.$2]}));
    } catch (_) {}
  }
}
