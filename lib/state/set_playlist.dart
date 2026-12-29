import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/state/playlist_controller.dart';
import 'package:sidedeck/state/playlist_store.dart';

/// The playlist made when you press Start: every track on the phone that fits
/// the chosen settings, plus the ones that arrive while the set runs.
class SetPlaylist {
  SetPlaylist._();

  static const _prefsKey = 'local_playlists';
  static Timer? _timer;

  /// Taken out by hand: never put back by the set that is still running.
  static final Set<String> removed = {};
  static String? _id;

  /// For example "House +2 · 113-135 BPM · 29 Dec 02:14".
  static String nameFor(List<String> genres, {int? bpmLo, int? bpmHi, int decade = 0, required DateTime at}) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      if (genres.isEmpty) 'Set' else if (genres.length <= 2) genres.join(' + ') else '${genres.first} +${genres.length - 1}',
      if (bpmLo != null && bpmHi != null) '$bpmLo-$bpmHi BPM',
      if (decade != 0) '${decade}s',
      '${at.day} ${months[at.month - 1]} ${two(at.hour)}:${two(at.minute)}',
    ].join(' · ');
  }

  /// Makes a new playlist called [name] and keeps adding what [matching]
  /// returns for as long as [running] says the set is on.
  static Future<void> start(String name, List<String> Function() matching, bool Function() running) async {
    _timer?.cancel();
    _id = null;
    await _add(name, matching());
    _timer = Timer.periodic(const Duration(seconds: 30), (t) async {
      if (!running()) {
        t.cancel();
        return;
      }
      await _add(name, matching());
    });
  }

  /// The playlist is only made once there is something to put in it, and is
  /// not made again if you delete it.
  static Future<void> _add(String name, List<String> paths) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final store = PlaylistStore.decode(prefs.getString(_prefsKey));
      if (_id == null && paths.isEmpty) return;
      final id = _id ??= store.create(name).id;
      if (store.byId(id) == null) {
        _timer?.cancel();
        return;
      }
      var changed = false;
      for (final p in paths) {
        if (!removed.contains(p) && File(p).existsSync() && store.add(id, p)) changed = true;
      }
      if (!changed) return;
      await prefs.setString(_prefsKey, store.encode());
      await PlaylistController.reloadAll();
    } catch (_) {
      // Best effort: the set plays on without its playlist.
    }
  }

  /// Saves [paths] in that order as playlist [id] (a new one called [name]
  /// when [id] is null). Returns its id, or null if it has been deleted.
  static Future<String?> save(String name, List<String> paths, {String? id}) async {
    final prefs = await SharedPreferences.getInstance();
    final store = PlaylistStore.decode(prefs.getString(_prefsKey));
    final list = id == null ? store.create(name) : store.byId(id);
    if (list == null) return null;
    list.paths
      ..clear()
      ..addAll(paths);
    await prefs.setString(_prefsKey, store.encode());
    await PlaylistController.reloadAll();
    return list.id;
  }

  /// Takes [out] from playlist [id] and, when [into] is given, puts that
  /// track in the same place. Returns the tracks now in it.
  static Future<List<String>?> swap(String id, String out, [String? into]) async {
    removed.add(out);
    if (into != null) removed.remove(into);
    final prefs = await SharedPreferences.getInstance();
    final store = PlaylistStore.decode(prefs.getString(_prefsKey));
    final list = store.byId(id);
    if (list == null) return null;
    replaceIn(list.paths, out, into);
    await prefs.setString(_prefsKey, store.encode());
    await PlaylistController.reloadAll();
    return list.paths;
  }

  static void replaceIn(List<String> paths, String out, String? into) {
    final at = paths.indexOf(out);
    if (at < 0) return;
    paths.removeAt(at);
    if (into != null && !paths.contains(into)) paths.insert(at, into);
  }

  // ---- Suggestions: tracks in a playlist that are not downloaded yet. ------
  static const _wantedKey = 'playlist_wanted_v1';

  /// Playlist id -> its suggested (artist, title) pairs.
  static Future<Map<String, List<(String, String)>>> wanted() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_wantedKey);
      return {
        for (final e in (jsonDecode(raw ?? '{}') as Map).entries)
          '${e.key}': [for (final t in (e.value as List)) (t[0] as String, t[1] as String)],
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> setWanted(String id, List<(String, String)> tracks) async {
    final all = await wanted();
    if (tracks.isEmpty) {
      all.remove(id);
    } else {
      all[id] = tracks;
    }
    await (await SharedPreferences.getInstance()).setString(
        _wantedKey,
        jsonEncode({
          for (final e in all.entries) e.key: [for (final t in e.value) [t.$1, t.$2]],
        }));
  }

  /// Adds suggestions to the set's playlist, making it if nothing on the phone
  /// had made it yet.
  static Future<void> suggest(String name, List<(String, String)> tracks) async {
    if (tracks.isEmpty) return;
    var id = _id;
    if (id == null) {
      id = _id = await save(name, const []);
    }
    if (id != null) await setWanted(id, tracks);
  }

  /// True when [file] (a title, artist and path run together) is that song:
  /// it has the first artist and every word of the title.
  static bool isSameTrack(String artist, String title, String file) {
    List<String> words(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[(\[][^)\]]*(original|extended|radio|feat)[^)\]]*[)\]]'), ' ')
        .split(RegExp(r'[^a-z0-9\u00c0-\u024f]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final have = words(file).toSet();
    final want = [...words(artist.split(RegExp(r',|&| feat| ft\.')).first), ...words(title)];
    return want.isNotEmpty && want.every(have.contains);
  }

  /// Saves a DJ's playlist: the suggested tracks already on the phone go in
  /// it, the rest are listed as not downloaded yet. The same [name] is reused.
  /// [onPhone] is (path, title artist and file name) for each track there.
  static Future<void> saveSuggestions(String name, List<(String, String)> tracks, List<(String, String)> onPhone) async {
    final old = (await saved()).where((p) => p.name == name);
    final paths = <String>[if (old.isNotEmpty) ...old.first.paths];
    final left = <(String, String)>[];
    for (final t in tracks) {
      final got = onPhone.where((f) => isSameTrack(t.$1, t.$2, f.$2));
      if (got.isEmpty) {
        left.add(t);
      } else if (!paths.contains(got.first.$1)) {
        paths.add(got.first.$1);
      }
    }
    final id = await save(name, paths, id: old.isEmpty ? null : old.first.id);
    if (id != null) await setWanted(id, left);
  }

  static Future<void> _queue = Future.value();

  /// A download has landed: every playlist waiting for that track gets it.
  static Future<void> arrived(String artist, String title, String path) {
    return _queue = _queue.then((_) async {
      try {
        final all = await wanted();
        for (final e in all.entries) {
          final hit = e.value.where((w) => isSameTrack(w.$1, w.$2, '$artist $title'));
          if (hit.isEmpty) continue;
          final list = (await saved()).where((p) => p.id == e.key);
          if (list.isEmpty) continue;
          final paths = [...list.first.paths, if (!list.first.paths.contains(path)) path];
          await save(list.first.name, paths, id: e.key);
          await setWanted(e.key, [for (final w in e.value) if (w != hit.first) w]);
        }
      } catch (_) {
        // The Library matches it up the next time it is opened.
      }
    });
  }

  /// Tracks whose files are being cleared to make room: each playlist holding
  /// one lists it as not downloaded yet, so it can be heard or fetched again.
  /// [gone] is path to (artist, title).
  static Future<void> cleared(Map<String, (String, String)> gone) {
    return _queue = _queue.then((_) async {
      try {
        final waiting = await wanted();
        for (final p in await saved()) {
          final hit = p.paths.where(gone.containsKey).toList();
          if (hit.isEmpty) continue;
          final list = [...?waiting[p.id]];
          for (final path in hit) {
            if (!list.contains(gone[path])) list.add(gone[path]!);
          }
          await save(p.name, [for (final path in p.paths) if (!gone.containsKey(path)) path], id: p.id);
          await setWanted(p.id, list);
        }
      } catch (e) {
        // Room matters more than the list.
      }
    });
  }

  /// Artist and title of a file, from its name when the tags lack an artist.
  static (String, String) nameOf(String artist, String title, String path) {
    if (artist.trim().isNotEmpty) return (artist, title);
    final file = path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
    final i = file.indexOf(' - ');
    return i < 0 ? ('', title) : (file.substring(0, i).replaceFirst(RegExp(r'^\d+[. ]+'), ''), file.substring(i + 3));
  }

  static Future<void> delete(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final store = PlaylistStore.decode(prefs.getString(_prefsKey));
    if (!store.delete(id)) return;
    await prefs.setString(_prefsKey, store.encode());
    await setWanted(id, const []);
    await PlaylistController.reloadAll();
  }

  /// The saved playlists, newest last.
  static Future<List<Playlist>> saved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return PlaylistStore.decode(prefs.getString(_prefsKey)).playlists;
    } catch (_) {
      return const [];
    }
  }
}
