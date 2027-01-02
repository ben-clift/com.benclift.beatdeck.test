import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sidedeck/state/library_controller.dart';
import 'package:sidedeck/state/starred.dart';
import 'package:sidedeck/suggest/artist_counts.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/discogs_artist.dart';
import 'package:sidedeck/suggest/dj_lists.dart';
import 'package:sidedeck/theme/sidedeck_theme.dart';
import 'package:sidedeck/theme/theme_settings.dart';
import 'package:sidedeck/ui/artist_page.dart';
import 'package:sidedeck/ui/set_ideas_page.dart';
import 'package:sidedeck/ui/track_links.dart';
import 'package:sidedeck/ui/year_range.dart';

/// Type an artist and see who is near them. Tap a name to move there; the
/// button closes the page and returns the name in the middle.
class ArtistMapPage extends StatefulWidget {
  const ArtistMapPage({super.key, this.start = '', this.genres = const [], this.genre = '', this.year, this.library, this.embedded = false, this.onChosen, this.onCentre, this.onExpand, this.onGenre});

  /// A genre chosen on the Genre tab, by its name.
  final ValueChanged<String>? onGenre;

  /// Opens the front page's map over the whole screen, at the artist shown.
  final ValueChanged<String>? onExpand;

  /// True when the map is the front page itself rather than a page over it.
  final bool embedded;

  /// "Get tracks like" and moving about, for the front page.
  final ValueChanged<String>? onChosen, onCentre;

  /// Where downloads from an artist's page go.
  final LibraryController? library;

  /// The year chosen, shared with the DJ search. 0 is any year.
  final ValueNotifier<YearRange>? year;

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
  bool _fromLists = false; // the map is from playlists, not Deezer's own list
  List<(String, String)> _links = const []; // which shown artists are alike
  List<String> _styles = const []; // the genres the middle artist works in
  String _style = ''; // '' shows alike artists, else that genre's artists
  List<String> _inStyle = const [];
  late final ValueNotifier<YearRange> _year = widget.year ?? ValueNotifier(anyYears);
  final Map<String, Set<int>> _years = {}; // when each artist released
  bool _checkingYears = false;

  /// The artists on the map: with a year chosen, only those who released then.
  List<String> get _shown {
    final all = _style.isEmpty ? _near : _inStyle;
    final y = _year.value;
    return y == anyYears ? all : [for (final n in all) if (_years[n]?.any((x) => inYears(x, y)) ?? false) n];
  }

  /// Looks up release years for the names on the map, a few at a time.
  Future<void> _checkYears() async {
    if (_year.value == anyYears) return;
    final ask = _ask;
    final wanted = [for (final n in _style.isEmpty ? _near : _inStyle) if (!_years.containsKey(n)) n];
    if (wanted.isEmpty) return;
    setState(() => _checkingYears = true);
    for (var i = 0; i < wanted.length && mounted && ask == _ask; i += 6) {
      await Future.wait([
        for (final n in wanted.skip(i).take(6))
          () async {
            try {
              final got = await ArtistMap.years(n);
              _years[n] = got;
            } catch (_) {} // left off the map until it can be checked
          }(),
      ]);
      if (mounted) setState(() {});
    }
    if (mounted && ask == _ask) setState(() => _checkingYears = false);
  }

  /// Their tracks, remixes and DJ sets.
  void _open(String name) {
    final library = widget.library;
    if (library == null) return;
    _stop();
    setState(() => _playing = '');
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArtistPage(name: name, library: library)));
  }

  void _pickYear(YearRange year) {
    _stop();
    setState(() {
      _year.value = year;
      _playing = '';
      _songs = _theirs ? ArtistMap.allTracks(_centre) : null;
      if (_theirs) _loadDiscogs();
    });
    _checkYears();
  }
  String _note = '';
  int _ask = 0;
  List<String> _others = const []; // close names, when not found
  late String _genre = widget.genres.any((g) => g.$1 == widget.genre) ? widget.genre : (widget.genres.isEmpty ? '' : widget.genres.first.$1);
  String _sub = ''; // '' is the whole genre
  Future<List<String>>? _tagged;
  bool _picking = false; // showing the suggestions over a map
  bool _theirs = false; // showing the middle artist's own tracks
  Future<List<ArtistTrack>>? _songs;
  // Discogs comes in after Deezer, which is much quicker.
  DiscogsFound _discogs = (tracks: const [], labels: const []);
  bool _hasDiscogs = true, _askingDiscogs = false;

  Future<void> _loadDiscogs() async {
    final who = _centre;
    final ready = await DiscogsArtist.ready;
    if (!mounted) return;
    setState(() {
      _hasDiscogs = ready;
      _askingDiscogs = ready;
    });
    if (!ready) return;
    final found = await DiscogsArtist.find(who);
    if (!mounted || who != _centre) return;
    setState(() {
      _discogs = found;
      _askingDiscogs = false;
    });
  }
  String _playing = ''; // the preview link that is sounding
  static const _player = MethodChannel('beatdeck/preview');
  final _counts = ArtistCounts();
  late final Future<void> _ready = Future.wait([_counts.load(), Starred.instance.load()]);

  /// "3" is how often you chose them, "★2" how many of their tracks you starred.
  String _label(String name) {
    final picks = _counts.of(name);
    final stars = Starred.instance.items.where((t) => t.artist.toLowerCase() == name.toLowerCase()).length;
    return [name, if (picks > 0) '$picks', if (stars > 0) '★$stars'].join('  ');
  }

  @override
  void initState() {
    super.initState();
    DiscogsArtist.ready.then((has) {
      if (mounted) setState(() => _hasDiscogs = has);
    }).catchError((_) {});
    _ready.then((_) {
      if (mounted) setState(() {});
    });
    // On the front page there is always a map to look at.
    var first = widget.start;
    if (first.isEmpty && widget.embedded) first = djLists[_genre]?.first ?? '';
    if (first.isNotEmpty) _go(first, chosen: false);
  }

  @override
  void dispose() {
    _stop();
    _name.dispose();
    super.dispose();
  }

  void _stop() => _player.invokeMethod<void>('stop').catchError((_) {});

  Future<void> _preview(String url) async {
    if (_playing == url) {
      _stop();
      setState(() => _playing = '');
      return;
    }
    setState(() => _playing = url);
    try {
      await _player.invokeMethod<void>('play', {'path': url, 'startMs': 0, 'lenMs': 31000});
    } catch (_) {
      if (mounted) setState(() => _note = 'Could not play that preview.');
    }
  }

  void _tab(bool theirs) {
    if (!theirs) _stop();
    setState(() {
      _theirs = theirs;
      if (theirs) {
        if (_songs == null) {
          _songs = ArtistMap.allTracks(_centre);
          _loadDiscogs();
        }
      } else {
        _playing = '';
      }
    });
  }

  /// [chosen] is false when it was not your pick: opening, or going back.
  Future<void> _go(String name, {bool back = false, bool chosen = true}) async {
    if (name.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final ask = ++_ask;
    setState(() => _note = 'Looking around $name…');
    try {
      final got = await ArtistMap.near(name);
      if (!mounted || ask != _ask) return;
      if (chosen && !back && got.$1 != null) {
        await _ready;
        await _counts.add(got.$1!);
        if (!mounted || ask != _ask) return;
      }
      _stop();
      setState(() {
        _others = got.$1 == null ? got.$2 : const [];
        final found = got.$1;
        if (found == null) {
          _note = 'Deezer has no artist called $name.${_others.isEmpty ? ' Check the spelling.' : ' Did you mean one of these?'}';
          return;
        }
        if (!back && _centre.isNotEmpty) _trail.add(_centre);
        _centre = found;
        widget.onCentre?.call(found);
        _near = got.$2;
        _fromLists = got.$3;
        _links = const [];
        _styles = const [];
        _style = '';
        _inStyle = const [];
        _name.text = found;
        _note = '';
        _picking = false;
        _playing = '';
        _theirs = false; // the map first; their tracks are the other tab
        _songs = null;
        _discogs = (tracks: const [], labels: const []);
        _askingDiscogs = false;
        _checkingYears = false;
      });
      _checkYears();
      if (got.$1 != null && !got.$3) _group(got.$1!, ask);
      if (got.$1 != null) _loadStyles(got.$1!, ask);
    } catch (_) {
      if (mounted && ask == _ask) setState(() => _note = 'Could not look that up. Check your internet.');
    }
  }

  /// Moves alike artists next to each other, once Deezer has said who is.
  Future<void> _group(String name, int ask) async {
    try {
      final links = await ArtistMap.links(name);
      if (mounted && ask == _ask) setState(() => _links = links);
    } catch (_) {} // the map still works, ungrouped
  }

  Future<void> _loadStyles(String name, int ask) async {
    try {
      final styles = await ArtistMap.genresOf(name);
      if (mounted && ask == _ask) setState(() => _styles = styles);
    } catch (_) {} // no genre buttons this time
  }

  /// Fills the map with another of their genres, or (with '') who is alike.
  Future<void> _pickStyle(String style) async {
    setState(() {
      _style = style;
      _inStyle = const [];
      _note = style.isEmpty ? '' : 'Looking up $style…';
    });
    if (style.isEmpty) {
      _checkYears();
      return;
    }
    final ask = _ask;
    final centre = ArtistMap.key(_centre);
    final names = [for (final n in await artistsTagged(style)) if (ArtistMap.key(n) != centre) n].take(24).toList();
    if (!mounted || ask != _ask || _style != style) return;
    setState(() {
      _inStyle = names;
      _note = names.isEmpty ? 'Nobody found for $style.' : '';
    });
    _checkYears();
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: widget.embedded ? null : AppBar(backgroundColor: t.bg, title: const Text('Artist map')),
      body: SafeArea(
        child: Column(children: [
          if (widget.embedded)
            Row(children: [
              const SizedBox(width: 14),
              Text('ARTIST MAP', style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 20, letterSpacing: 2.4, color: t.accentA)),
              const Spacer(),
              if (widget.onExpand != null)
                TextButton.icon(
                  onPressed: () {
                    _stop();
                    setState(() => _playing = '');
                    widget.onExpand!(_centre);
                  },
                  icon: const Icon(Icons.fullscreen),
                  label: const Text('Full screen'),
                ),
            ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: TextField(
              controller: _name,
              textInputAction: TextInputAction.search,
              onSubmitted: _go,
              decoration: InputDecoration(
                hintText: 'Search an artist',
                isDense: true,
                prefixIcon: _trail.isEmpty
                    ? const Icon(Icons.search)
                    : IconButton(tooltip: 'Back to ${_trail.last}', icon: const Icon(Icons.undo), onPressed: () => _go(_trail.removeLast(), back: true)),
                suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.arrow_forward), onPressed: () => _go(_name.text)),
              ),
            ),
          ),
          // Map or tracks on the left, the year on the right: one line.
          if (_centre.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                // 0 the map, 1 their tracks, 2 choose by genre.
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Map')),
                    ButtonSegment(value: 1, label: Text('Tracks')),
                    ButtonSegment(value: 2, label: Text('Genre')),
                  ],
                  selected: {_picking ? 2 : (_theirs ? 1 : 0)},
                  onSelectionChanged: (v) {
                    setState(() => _picking = v.first == 2);
                    if (v.first != 2) _tab(v.first == 1);
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(fit: BoxFit.scaleDown, child: YearRangeButton(value: _year.value, onChanged: _pickYear)),
                  ),
                ),
              ]),
            ),
          if (_note.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_note, style: TextStyle(color: t.muted))),
          if (_centre.isNotEmpty && !_picking && !_theirs && _styles.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(children: [
                for (final s in ['', ..._styles])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: Text(s.isEmpty ? 'Alike' : s), selected: _style == s, onSelected: (_) => _pickStyle(s)),
                  ),
              ]),
            ),
          if (_centre.isNotEmpty && !_picking && !_theirs && _fromLists && _style.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text('Deezer lists nobody similar to $_centre, so this map is from playlists with their name.',
                  textAlign: TextAlign.center, style: TextStyle(color: t.muted, fontSize: 13)),
            ),
          if (_note.isNotEmpty && _others.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(spacing: 8, runSpacing: 4, children: [for (final n in _others) ActionChip(label: Text(n), onPressed: () => _go(n))]),
            ),
          Expanded(
              child: _centre.isEmpty || _picking
                  ? _suggestions()
                  : (_theirs
                      ? _tracks()
                      : (_shown.isEmpty
                          ? Center(
                              child: Text(
                                  _year.value != anyYears
                                      ? (_checkingYears ? 'Checking who released in ${yearsText(_year.value)}…' : 'Nobody here released in ${yearsText(_year.value)}.')
                                      : (_style.isEmpty ? 'No similar artists found for $_centre yet.\nTheir own music is under Tracks.' : ''),
                                  textAlign: TextAlign.center, style: TextStyle(color: t.muted)))
                          : Container(
                              margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                              clipBehavior: Clip.antiAlias,
                              decoration: t.box(size: 300),
                              child: LayoutBuilder(builder: (context, c) => _map(context, c.biggest)),
                            )))),
          if (_centre.isNotEmpty && !_picking && !_theirs && widget.library != null)
            Text('Tap a name to move there  ·  double-tap for their music', style: TextStyle(color: t.muted, fontSize: 13)),
          if (_centre.isNotEmpty && !_picking)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => widget.embedded ? widget.onChosen?.call(_centre) : Navigator.pop(context, _centre),
                  icon: const Icon(Icons.queue_music),
                  label: Text('Get tracks like $_centre', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  /// All the middle artist's tracks, with or without a preview.
  Widget _tracks() {
    final t = ThemeSettings.instance;
    return FutureBuilder<List<ArtistTrack>>(
      future: _songs,
      builder: (_, got) {
        if (got.connectionState == ConnectionState.waiting) {
          return Center(child: Text('Finding tracks by $_centre…', style: TextStyle(color: t.muted)));
        }
        final year = _year.value;
        final all = DiscogsArtist.merge(got.data ?? const <ArtistTrack>[], _discogs.tracks);
        final songs = [for (final s in all) if (inYears(s.year, year)) s];
        if (songs.isEmpty) return Center(child: Text('No tracks found for $_centre${year == anyYears ? '' : ' in ${yearsText(year)}'}.', style: TextStyle(color: t.muted)));
        return ListView.builder(
          itemCount: songs.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FilledButton.tonalIcon(
                    onPressed: () {
                      _stop();
                      setState(() => _playing = '');
                      Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => SetIdeasPage(artist: _centre, own: all, labels: _discogs.labels, library: widget.library)));
                    },
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Suggest a set'),
                  ),
                  const SizedBox(height: 8),
                  Text('${songs.length} tracks${year == anyYears ? '' : ' from ${yearsText(year)}'}${_discogs.tracks.isEmpty ? ' on Deezer' : ' on Deezer and Discogs'}.'
                      '${_askingDiscogs ? ' Checking Discogs…' : ''} Artists with the same name can get mixed up.',
                      style: TextStyle(color: t.muted, fontSize: 13)),
                  if (!_hasDiscogs)
                    TextButton.icon(
                      onPressed: () async {
                        if (await askDiscogsToken(context)) _loadDiscogs();
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('Add Discogs (free) for more tracks'),
                    ),
                ]),
              );
            }
            final s = songs[i - 1];
            return TrackRow(
              track: s,
              library: widget.library,
              playing: _playing == s.preview,
              onPlay: () => _preview(s.preview),
              note: s.year > 0 ? '${s.year}' : '',
            );
          },
        );
      },
    );
  }

  // The last "top artists of these years" lookup, so a redraw does not repeat it.
  Future<List<String>>? _top;
  String _topFor = '';

  Future<List<String>> _topArtists() {
    final years = _year.value;
    // "2000s house" and "Reggae & dub" are searched as "house" and "reggae".
    final word = _sub.isNotEmpty ? _sub : _genre.replaceFirst(RegExp(r'^\d+s '), '').split('&').first.trim().toLowerCase();
    final want = '$word|$years|$_hasDiscogs';
    if (want != _topFor) {
      _topFor = want;
      _top = ArtistMap.topIn(word, years.$1, years.$2);
    }
    return _top!;
  }

  /// Artists for a genre or sub-genre, to start the map from.
  Widget _suggestions() {
    if (widget.genres.isEmpty) return const SizedBox.shrink();
    final subs = widget.genres.firstWhere((g) => g.$1 == _genre).$2;
    final main = djLists[_genre] ?? const <String>[];
    Widget chips(List<String> names) => Wrap(spacing: 8, runSpacing: 4, children: [
          for (final n in names) ActionChip(label: Text(_label(n)), onPressed: () => _go(n)),
        ]);
    Widget head(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        if (_counts.top().isNotEmpty) ...[
          head('Your favourites (times chosen)'),
          chips([for (final p in _counts.top()) p.$1]),
        ],
        DropdownButton<String>(
          isExpanded: true,
          value: _genre,
          items: [for (final g in widget.genres) DropdownMenuItem(value: g.$1, child: Text(g.$1))],
          onChanged: (v) {
            setState(() {
              _genre = v!;
              _sub = '';
              _tagged = null;
            });
            widget.onGenre?.call(v!);
          },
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
        // With years chosen, the list is who was big then; otherwise the usual names.
        if (_year.value != anyYears)
          FutureBuilder<List<String>>(
            future: _topArtists(),
            builder: (_, got) {
              final names = got.data ?? const <String>[];
              final what = '${_sub.isEmpty ? _genre : _sub}, ${yearsText(_year.value)}';
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                head(got.connectionState == ConnectionState.waiting
                    ? 'Finding the top artists for $what…'
                    : (names.isEmpty ? 'Nobody found for $what' : 'Top artists: $what')),
                if (got.connectionState != ConnectionState.waiting) chips(names),
                if (!_hasDiscogs)
                  TextButton.icon(
                    onPressed: () async {
                      if (await askDiscogsToken(context) && mounted) setState(() => _hasDiscogs = true);
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Add Discogs (free) for better picks'),
                  ),
              ]);
            },
          )
        else ...[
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
      ],
    );
  }

  /// Bigger names are closer to the middle artist; names near each other are
  /// alike.
  Widget _map(BuildContext context, Size area) {
    final t = ThemeSettings.instance;
    final names = [_centre, ..._shown];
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
          final p = TextPainter(text: TextSpan(text: _label(names[i]), style: style(i)), textDirection: TextDirection.ltr, textScaler: scale, maxLines: 1)
            ..layout(maxWidth: area.width - 24);
          final s = Size(p.width + (i <= 12 ? 22 : 12), p.height + (i <= 12 ? 14 : 8));
          p.dispose();
          return s;
        }(),
    ];
    final number = {for (var i = 0; i < names.length; i++) names[i]: i};
    final links = [
      for (final (a, b) in _style.isEmpty ? _links : const <(String, String)>[])
        if (number[a] != null && number[b] != null) (number[a]!, number[b]!),
    ];
    final spots = ArtistMap.layout(area, sizes, links.isEmpty ? null : ArtistMap.cluster(names.length, links));
    return Stack(children: [
      Positioned.fill(
        child: CustomPaint(
          painter: _Web(
            spots.isEmpty ? null : spots[0]?.center,
            [for (var i = 1; i < names.length && i <= 12; i++) if (spots[i] != null) spots[i]!.center],
            t.accentA,
          ),
        ),
      ),
      for (var i = 0; i < names.length; i++)
        if (spots[i] != null)
          AnimatedPositioned.fromRect(
            key: ValueKey(names[i]),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOut,
            rect: spots[i]!,
            child: InkWell(
              onTap: i == 0 ? null : () => _go(names[i]),
              onDoubleTap: () => _open(names[i]),
              borderRadius: BorderRadius.circular(30),
              child: Center(
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: i <= 12 ? 9 : 4, vertical: i <= 12 ? 4 : 1),
                  decoration: i > 12
                      ? null
                      : BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          color: i == 0 ? t.accentA : t.panelAlt,
                          border: Border.all(color: i == 0 ? t.accentA : (i <= 5 ? t.accentA.withValues(alpha: .55) : t.line)),
                          boxShadow: i == 0 ? [BoxShadow(color: t.accentA.withValues(alpha: .45), blurRadius: 18)] : null,
                        ),
                  // The middle name is on a solid colour: dark or light, whichever reads.
                  child: Text(_label(names[i]),
                      style: i == 0 ? style(i).copyWith(color: t.accentA.computeLuminance() > 0.35 ? Colors.black : Colors.white) : style(i),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
    ]);
  }
}

/// Faint rings round the middle artist and a line to each of the closest.
class _Web extends CustomPainter {
  _Web(this.centre, this.near, this.colour);

  final Offset? centre;
  final List<Offset> near;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final c = centre;
    if (c == null) return;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = colour.withValues(alpha: .08);
    for (var r = 70.0; r < size.longestSide; r += 70) {
      canvas.drawCircle(c, r, ring);
    }
    for (var i = 0; i < near.length; i++) {
      canvas.drawLine(c, near[i], Paint()..color = colour.withValues(alpha: i < 5 ? .35 : .14));
    }
  }

  @override
  bool shouldRepaint(_Web old) => old.centre != centre || old.colour != colour || !listEquals(old.near, near);
}
