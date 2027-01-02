import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/automix/set_flow.dart';
import 'package:sidedeck/state/library_controller.dart';
import 'package:sidedeck/state/set_playlist.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/auto_fetch.dart';
import 'package:sidedeck/suggest/set_ideas.dart';
import 'package:sidedeck/suggest/suggest_service.dart';
import 'package:sidedeck/theme/theme_settings.dart';
import 'package:sidedeck/ui/track_links.dart';

/// Suggests a set round [artist]: choose the type and length, as in Mixing.
class SetIdeasPage extends StatefulWidget {
  const SetIdeasPage({super.key, required this.artist, required this.own, this.labels = const [], this.library});

  final String artist;
  final List<ArtistTrack> own;
  final List<String> labels; // the artist's labels on Discogs
  final LibraryController? library;

  @override
  State<SetIdeasPage> createState() => _SetIdeasPageState();
}

class _SetIdeasPageState extends State<SetIdeasPage> {
  static const _player = MethodChannel('beatdeck/preview');
  static const _lengths = [(15, '15 min'), (30, '30 min'), (45, '45 min'), (60, '1 hr'), (90, '1½ hrs'), (120, '2 hrs'), (180, '3 hrs'), (240, '4 hrs')];
  FlowArc _arc = FlowArc.journey;
  int _minutes = 60;
  Future<({List<SetIdea> pool, Set<String> labels})>? _gathered;
  List<SetIdea> _set = const [];
  Set<String> _labels = const {};
  bool _busy = false;
  String _note = '';
  String _playing = '';

  @override
  void initState() {
    super.initState();
    // Start with the set style and length chosen in Mixing.
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        final a = p.getInt('mix_arc') ?? 0;
        if (a > 0 && a < FlowArc.values.length) _arc = FlowArc.values[a];
        final l = (p.getDouble('mix_length') ?? 0).round();
        if (_lengths.any((x) => x.$1 == l)) _minutes = l;
      });
    });
  }

  @override
  void dispose() {
    _player.invokeMethod<void>('stop').catchError((_) {});
    super.dispose();
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _note = '';
    });
    try {
      final got = await (_gathered ??= SetIdeas.gather(widget.artist, widget.own));
      if (!mounted) return;
      setState(() {
        _labels = {...got.labels, for (final l in widget.labels) SetIdeas.labelKey(l)}..remove('');
        _set = SetIdeas.pick(got.pool, _labels, _arc, _minutes);
        if (_set.isEmpty) _note = 'Not enough tracks found to make a set.';
      });
    } catch (_) {
      _gathered = null;
      if (mounted) setState(() => _note = 'Could not look that up. Check your internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview(String url) async {
    final stop = _playing == url;
    setState(() => _playing = stop ? '' : url);
    try {
      await _player.invokeMethod<void>(stop ? 'stop' : 'play', {'path': url, 'startMs': 0, 'lenMs': 31000});
    } catch (_) {
      if (mounted) setState(() => _playing = '');
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    final name = '${widget.artist} ${_arc.label} set';
    // Tracks already on the phone go straight in; the rest are listed in it.
    await SetPlaylist.saveSuggestions(name, [
      for (final i in _set) (i.track.by, i.track.title),
    ], [
      for (final t in widget.library?.tracks ?? const []) (t.path, '${t.artist} ${t.title} ${t.path.split('/').last}'),
    ]);
    if (mounted) _say('Saved as the playlist "$name" in your library.');
  }

  void _getAll() {
    AutoFetch.instance.enqueueTracks([for (final i in _set) Suggestion(i.track.by, i.track.title, 0, 'your request')], widget.library!);
    _say('Getting ${_set.length} tracks. They go in your library as they arrive.');
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    Widget head(String text) => Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 6), child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800)));
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: Text('Set: ${widget.artist}')),
      body: SafeArea(
        child: ListView(children: [
          head('Type of set'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final a in FlowArc.values)
                if (a != FlowArc.off && a != FlowArc.locked && a != FlowArc.harmonic)
                  ChoiceChip(label: Text(a.label), selected: _arc == a, onSelected: (_) => setState(() => _arc = a)),
            ]),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 0), child: Text(_arc.blurb, style: TextStyle(color: t.muted, fontSize: 13))),
          head('Length'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final l in _lengths) ChoiceChip(label: Text(l.$2), selected: _minutes == l.$1, onSelected: (_) => setState(() => _minutes = l.$1)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: FilledButton.icon(
              onPressed: _busy ? null : _make,
              icon: const Icon(Icons.auto_awesome),
              label: Text(_busy ? 'Looking, about half a minute…' : (_set.isEmpty ? 'Suggest a set' : 'Suggest again')),
            ),
          ),
          if (_note.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(_note)),
          if (_set.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                  '${_set.length} tracks, in playing order.${_labels.isEmpty ? '' : ' Labels: ${_labels.take(4).join(', ')}.'} '
                  'Deezer does not give a tempo for every track.',
                  style: TextStyle(color: t.muted, fontSize: 13)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: _save, icon: const Icon(Icons.playlist_add), label: const Text('Save playlist'))),
                if (widget.library != null) ...[
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: _getAll, icon: const Icon(Icons.download), label: const Text('Download all'))),
                ],
              ]),
            ),
            for (final i in _set)
              TrackRow(
                track: i.track,
                library: widget.library,
                playing: _playing == i.track.preview,
                onPlay: () => _preview(i.track.preview),
                note: [if (i.bpm > 0) '${i.bpm.round()} BPM', if (i.label.isNotEmpty) i.label].join('  ·  '),
              ),
          ],
        ]),
      ),
    );
  }
}
