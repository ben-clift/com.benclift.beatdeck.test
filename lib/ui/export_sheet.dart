import 'dart:io';
import 'package:sidedeck/theme/ph.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sidedeck/state/playlist_store.dart';
import 'package:sidedeck/state/set_playlist.dart';
import 'package:sidedeck/cloud/drive_upload.dart';
import 'package:sidedeck/state/library_controller.dart';
import 'package:sidedeck/state/ratings.dart';
import 'package:sidedeck/theme/sidedeck_theme.dart';

/// Pick tracks (filter by genre, BPM or favourites, and listen to a 30 second
/// snip from one minute in) and send them to Google Drive.
Future<void> showExportSheet(BuildContext context, List<LibraryTrack> shown, {LibraryController? lib, String? playlistId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ExportSheet(shown: shown, lib: lib, playlistId: playlistId),
  ).whenComplete(() => const MethodChannel('beatdeck/preview').invokeMethod<void>('stop').catchError((_) {}));
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({required this.shown, this.lib, this.playlistId});
  final String? playlistId;
  final List<LibraryTrack> shown;
  final LibraryController? lib;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  static const _ch = MethodChannel('beatdeck/preview');
  static const _noTag = 'No genre tag';

  late final Set<String> _sel = {for (final t in widget.shown) t.path};
  bool _busy = false;
  bool _favOnly = false;
  final Set<String> _genreSel = {}; // empty = every genre
  Map<String, String> _liveGenre = {};
  late final double _bpmLo;
  late final double _bpmHi;
  late RangeValues _bpm;
  String? _playing;
  static const _driveFolderName = 'BeatDeck';
  List<Playlist> _lists = [];
  Playlist? _list; // null = what the screen was opened with

  List<LibraryTrack> get _pool {
    final l = _list;
    if (l == null) return widget.shown;
    return [for (final t in widget.lib?.tracks ?? widget.shown) if (l.paths.contains(t.path)) t];
  }

  @override
  void initState() {
    super.initState();
    final bpms = [for (final t in widget.shown) if (t.hasAnalysis) t.bpm!];
    _bpmLo = bpms.isEmpty ? 60 : bpms.reduce((a, b) => a < b ? a : b).floorToDouble();
    _bpmHi = bpms.isEmpty ? 200 : (bpms.reduce((a, b) => a > b ? a : b).ceilToDouble().clamp(_bpmLo + 1, 400)).toDouble();
    _bpm = RangeValues(_bpmLo, _bpmHi);
    SetPlaylist.saved().then((l) {
      if (!mounted) return;
      setState(() {
        _lists = [for (final p in l.reversed) if (p.paths.isNotEmpty) p];
        _list = _lists.where((p) => p.id == widget.playlistId).firstOrNull;
        if (_list != null) _filtersChanged();
      });
    });
    Ratings.instance.load().then((_) {
      if (mounted) setState(() {});
    });
    // Genres are read from the files' tags in the background; pick them up as they arrive.
    final lib = widget.lib;
    if (lib != null) {
      lib.addListener(_refreshGenres);
      _refreshGenres();
      lib.readTags();
    }
  }

  void _refreshGenres() {
    final lib = widget.lib;
    if (lib == null || !mounted) return;
    _liveGenre = {for (final t in lib.tracks) if (t.genre.trim().isNotEmpty) t.path: t.genre.trim()};
    setState(() {});
  }

  @override
  void dispose() {
    widget.lib?.removeListener(_refreshGenres);
    super.dispose();
  }

  String _genreOf(LibraryTrack t) {
    final g = (_liveGenre[t.path] ?? t.genre).trim();
    return g.isEmpty ? _noTag : g;
  }

  /// Genre name -> how many of these tracks have it (biggest first).
  List<MapEntry<String, int>> get _genreCounts {
    final m = <String, int>{};
    for (final t in _pool) {
      m[_genreOf(t)] = (m[_genreOf(t)] ?? 0) + 1;
    }
    final l = m.entries.toList()
      ..sort((a, b) => a.key == _noTag ? 1 : (b.key == _noTag ? -1 : b.value.compareTo(a.value)));
    return l;
  }

  Future<void> _pickGenres() async {
    final counts = _genreCounts;
    final pick = {..._genreSel};
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Genres'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final e in counts)
                  CheckboxListTile(
                    dense: true,
                    value: pick.contains(e.key),
                    title: Text('${e.key} (${e.value})'),
                    onChanged: (v) => setD(() {
                      if (v == true) {
                        pick.add(e.key);
                      } else {
                        pick.remove(e.key);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => setD(pick.clear), child: const Text('Clear')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _genreSel
        ..clear()
        ..addAll(pick);
      _filtersChanged();
    });
  }

  List<LibraryTrack> get _visible {
    final bpmFiltered = _bpm.start > _bpmLo || _bpm.end < _bpmHi;
    return [
      for (final t in _pool)
        if ((_genreSel.isEmpty || _genreSel.contains(_genreOf(t))) &&
            (!_favOnly || Ratings.instance.starsOf(t.path) > 0) &&
            (!bpmFiltered || (t.hasAnalysis && t.bpm! >= _bpm.start && t.bpm! <= _bpm.end)))
          t,
    ];
  }

  void _filtersChanged() {
    // Selecting follows the filter: what you can see is what gets ticked.
    _sel
      ..clear()
      ..addAll(_visible.map((t) => t.path));
  }

  Future<void> _togglePlay(LibraryTrack t) async {
    try {
      if (_playing == t.path) {
        await _ch.invokeMethod<void>('stop');
        setState(() => _playing = null);
      } else {
        // 30 seconds from one minute in (earlier for short tracks).
        final dur = t.durationMs;
        final start = dur > 100000 ? 60000 : (dur > 40000 ? dur - 35000 : 0);
        await _ch.invokeMethod<void>('play', {'path': t.path, 'startMs': start, 'lenMs': 30000});
        setState(() => _playing = t.path);
        Future.delayed(const Duration(seconds: 31), () {
          if (mounted && _playing == t.path) setState(() => _playing = null);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not play that file.')));
      }
    }
  }

  /// Signs in to Google and uploads into BeatDeck/<genre> folders on the person's Drive.
  Future<void> _driveUpload() async {
    final items = [
      for (final t in _visible)
        if (_sel.contains(t.path) && File(t.path).existsSync())
          (path: t.path, genre: _list?.name ?? (_genreOf(t) == _noTag ? 'Unsorted' : _genreOf(t))),
    ];
    if (items.isEmpty) return;
    final up = DriveUploader(_driveFolderName);
    final progress = ValueNotifier<String>('Signing in to Google…');
    setState(() => _busy = true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Uploading to Google Drive'),
        content: ValueListenableBuilder<String>(
          valueListenable: progress,
          builder: (_, v, __) => Text(v),
        ),
        actions: [TextButton(onPressed: () => up.cancelled = true, child: const Text('Stop'))],
      ),
    );
    String msg;
    try {
      final r = await up.run(items, (d, n, name) {
        progress.value = name.isEmpty ? 'Finishing…' : '$d of $n\n$name';
      });
      msg = 'Uploaded ${r.uploaded}'
          '${r.skipped > 0 ? ', ${r.skipped} already there' : ''}'
          '${r.failed > 0 ? ', ${r.failed} failed (${r.lastError})' : ''}'
          '${up.cancelled ? ' (stopped)' : ''}. Find them in Drive under $_driveFolderName.';
    } catch (e) {
      final t = '$e';
      msg = t.contains('10') || t.contains('DEVELOPER')
          ? 'Google sign-in is not set up for this app yet (error 10). It needs the one-off Google Cloud setup.'
          : 'Upload stopped: $t';
    }
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 8)));
      setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final files = [
      for (final t in _visible)
        if (_sel.contains(t.path) && File(t.path).existsSync()) XFile(t.path),
    ];
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      // Opens the phone's share sheet: choose Drive (Save to Drive) there.
      await SharePlus.instance.share(ShareParams(files: files, subject: 'BeatDeck tracks'));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not share: $e')));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.85;
    final vis = _visible;
    final nSel = vis.where((t) => _sel.contains(t.path)).length;
    return SizedBox(
      height: h,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Send to Google Drive',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                TextButton(
                  onPressed: () => setState(() => _sel
                    ..clear()
                    ..addAll(vis.map((t) => t.path))),
                  child: const Text('All'),
                ),
                TextButton(onPressed: () => setState(_sel.clear), child: const Text('None')),
              ],
            ),
          ),
          if (_lists.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<String>(
                isExpanded: true,
                value: _list?.id ?? '',
                items: [
                  const DropdownMenuItem(value: '', child: Text('All downloads')),
                  for (final p in _lists)
                    DropdownMenuItem(value: p.id, child: Text('${p.name} (${p.paths.length})', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() {
                  _list = _lists.where((p) => p.id == v).firstOrNull;
                  _genreSel.clear();
                  _filtersChanged();
                }),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickGenres,
                    icon: const Icon(Icons.library_music_outlined, size: 18),
                    label: Text(
                      _genreSel.isEmpty
                          ? 'All genres (${_genreCounts.length})'
                          : (_genreSel.length == 1 ? _genreSel.first : '${_genreSel.length} genres selected'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Icon(Icons.star, size: 18),
                Switch(
                  value: _favOnly,
                  onChanged: (v) => setState(() {
                    _favOnly = v;
                    _filtersChanged();
                  }),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('BPM ${_bpm.start.round()} – ${_bpm.end.round()}',
                    style: TextStyle(fontSize: 12, color: SideDeckTheme.muted)),
                Expanded(
                  child: RangeSlider(
                    values: _bpm,
                    min: _bpmLo,
                    max: _bpmHi,
                    onChanged: (v) => setState(() {
                      _bpm = v;
                      _filtersChanged();
                    }),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${vis.length} tracks shown. Tap play to hear 30 seconds from one minute in.',
                style: TextStyle(fontSize: 12, color: SideDeckTheme.muted),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: vis.length,
              itemBuilder: (_, i) {
                final t = vis[i];
                final on = _playing == t.path;
                final fav = Ratings.instance.starsOf(t.path) > 0;
                return ListTile(
                  dense: true,
                  leading: IconButton(
                    icon: Icon(on ? Icons.stop_circle_outlined : Icons.play_circle_outline, size: 30),
                    onPressed: () => _togglePlay(t),
                  ),
                  title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [
                      if (t.artist.isNotEmpty) t.artist,
                      if (t.hasAnalysis) '${t.bpm!.round()} BPM',
                      if (_genreOf(t) != _noTag) _genreOf(t),
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (fav) const Icon(Icons.star, size: 16),
                      Checkbox(
                        value: _sel.contains(t.path),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _sel.add(t.path);
                          } else {
                            _sel.remove(t.path);
                          }
                        }),
                      ),
                    ],
                  ),
                  onTap: () => setState(() {
                    if (!_sel.add(t.path)) _sel.remove(t.path);
                  }),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (nSel == 0 || _busy) ? null : _driveUpload,
                    icon: const Icon(Ph.cloudUploadOutlined),
                    label: Text(_busy ? 'Working…' : 'Upload $nSel to Drive ($_driveFolderName / genre folders)'),
                  ),
                ),
                TextButton(
                  onPressed: (nSel == 0 || _busy) ? null : _send,
                  child: const Text('Use the share sheet instead (no folders)'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
