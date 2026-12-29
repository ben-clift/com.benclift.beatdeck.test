import 'package:flutter/material.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/dj_lists.dart';
import 'package:sidedeck/theme/theme_settings.dart';

/// Type an artist and see who is near them. Tap a name to move there; the
/// button closes the page and returns the name in the middle.
class ArtistMapPage extends StatefulWidget {
  const ArtistMapPage({super.key, this.start = '', this.genres = const [], this.genre = ''});

  final String start;

  /// The front page's genres with their sub-genres, to suggest artists from.
  final List<(String, List<String>)> genres;

  /// The one to show first.
  final String genre;

  @override
  State<ArtistMapPage> createState() => _ArtistMapPageState();
}

class _ArtistMapPageState extends State<ArtistMapPage> {
  late final _name = TextEditingController(text: widget.start);
  final _trail = <String>[];
  String _centre = '';
  List<String> _near = const [];
  String _note = '';
  int _ask = 0;
  late String _genre = widget.genres.any((g) => g.$1 == widget.genre) ? widget.genre : (widget.genres.isEmpty ? '' : widget.genres.first.$1);
  String _sub = ''; // '' is the whole genre
  Future<List<String>>? _tagged;
  bool _picking = false; // showing the suggestions over a map

  @override
  void initState() {
    super.initState();
    if (widget.start.isNotEmpty) _go(widget.start);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _go(String name, {bool back = false}) async {
    if (name.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final ask = ++_ask;
    setState(() => _note = 'Looking around $name…');
    try {
      final got = await ArtistMap.near(name);
      if (!mounted || ask != _ask) return;
      setState(() {
        if (got == null || got.$2.isEmpty) {
          _note = 'Nothing found near $name. Check the spelling.';
          return;
        }
        if (!back && _centre.isNotEmpty) _trail.add(_centre);
        _centre = got.$1;
        _near = got.$2;
        _name.text = got.$1;
        _note = '';
        _picking = false;
      });
    } catch (_) {
      if (mounted && ask == _ask) setState(() => _note = 'Could not look that up. Check your internet.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: const Text('Artist map'), actions: [
        if (_centre.isNotEmpty)
          TextButton(
            onPressed: () => setState(() => _picking = !_picking),
            child: Text(_picking ? 'Map' : 'Suggestions'),
          ),
      ]),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(children: [
              if (_trail.isNotEmpty)
                IconButton(tooltip: 'Back to ${_trail.last}', icon: const Icon(Icons.undo), onPressed: () => _go(_trail.removeLast(), back: true)),
              Expanded(
                child: TextField(
                  controller: _name,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _go,
                  decoration: const InputDecoration(labelText: 'Artist', border: OutlineInputBorder(), isDense: true),
                ),
              ),
              IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: () => _go(_name.text)),
            ]),
          ),
          if (_note.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_note, style: TextStyle(color: t.muted))),
          Expanded(child: _centre.isEmpty || _picking ? _suggestions() : LayoutBuilder(builder: (context, c) => _map(context, c.biggest))),
          if (_centre.isNotEmpty && !_picking)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context, _centre),
                  icon: const Icon(Icons.queue_music),
                  label: Text('Get tracks like $_centre', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  /// Artists for a genre or sub-genre, to start the map from.
  Widget _suggestions() {
    if (widget.genres.isEmpty) return const SizedBox.shrink();
    final subs = widget.genres.firstWhere((g) => g.$1 == _genre).$2;
    final main = djLists[_genre] ?? const <String>[];
    Widget chips(List<String> names) => Wrap(spacing: 8, runSpacing: 4, children: [
          for (final n in names) ActionChip(label: Text(n), onPressed: () => _go(n)),
        ]);
    Widget head(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        DropdownButton<String>(
          isExpanded: true,
          value: _genre,
          items: [for (final g in widget.genres) DropdownMenuItem(value: g.$1, child: Text(g.$1))],
          onChanged: (v) => setState(() {
            _genre = v!;
            _sub = '';
            _tagged = null;
          }),
        ),
        DropdownButton<String>(
          isExpanded: true,
          value: _sub,
          items: [
            const DropdownMenuItem(value: '', child: Text('All of this genre')),
            for (final g in subs) DropdownMenuItem(value: g, child: Text(g)),
          ],
          onChanged: (v) => setState(() {
            _sub = v!;
            _tagged = _sub.isEmpty ? null : artistsTagged(_sub);
          }),
        ),
        if (_sub.isNotEmpty)
          FutureBuilder<List<String>>(
            future: _tagged,
            builder: (_, got) {
              final names = (got.data ?? const <String>[]).take(24).toList();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                head(got.connectionState == ConnectionState.waiting
                    ? 'Looking up $_sub…'
                    : (names.isEmpty ? 'Nobody found tagged $_sub' : 'Known for $_sub')),
                chips(names),
              ]);
            },
          ),
        head(_sub.isEmpty ? 'Tap an artist' : 'More from $_genre'),
        chips(main),
      ],
    );
  }

  /// Names nearer the middle are closer in sound, and bigger.
  Widget _map(BuildContext context, Size area) {
    final t = ThemeSettings.instance;
    final names = [_centre, ..._near];
    TextStyle style(int i) => TextStyle(
          fontFamily: DefaultTextStyle.of(context).style.fontFamily,
          fontSize: i == 0 ? 24 : (i <= 5 ? 18 : (i <= 12 ? 15 : 13)),
          fontWeight: i <= 5 ? FontWeight.w800 : FontWeight.w500,
          color: i == 0 ? t.accentA : (i <= 5 ? t.accentB : (i <= 12 ? t.text : t.muted)),
        );
    final scale = MediaQuery.textScalerOf(context);
    final sizes = [
      for (var i = 0; i < names.length; i++)
        () {
          final p = TextPainter(text: TextSpan(text: names[i], style: style(i)), textDirection: TextDirection.ltr, textScaler: scale, maxLines: 1)
            ..layout(maxWidth: area.width - 24);
          final s = Size(p.width + 14, p.height + 10);
          p.dispose();
          return s;
        }(),
    ];
    final spots = ArtistMap.layout(area, sizes);
    return Stack(children: [
      for (var i = 0; i < names.length; i++)
        if (spots[i] != null)
          Positioned.fromRect(
            rect: spots[i]!,
            child: InkWell(
              onTap: i == 0 ? null : () => _go(names[i]),
              child: Center(child: Text(names[i], style: style(i), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ),
          ),
    ]);
  }
}
