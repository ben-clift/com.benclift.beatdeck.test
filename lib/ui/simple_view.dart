import 'dart:async';
import 'package:sidedeck/ui/track_links.dart';
import 'package:sidedeck/ui/year_range.dart';
import 'package:sidedeck/automix/mood_scale.dart';
import 'package:sidedeck/ui/tidy_name.dart';
import 'package:sidedeck/automix/genre_drift.dart';
import 'package:sidedeck/automix/genre_hold.dart';
import 'package:sidedeck/theme/ph.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/automix/genre_family.dart';
import 'package:sidedeck/debug/debug_log.dart';
import 'package:sidedeck/debug/log_upload.dart';
import 'package:sidedeck/engine/open_problem.dart';
import 'package:sidedeck/mac/mac_sync.dart';
import 'package:sidedeck/soulseek/storage_guard.dart';
import 'package:sidedeck/soulseek/slsk_keeper.dart';
import 'package:sidedeck/soulseek/slsk_setup.dart';
import 'package:sidedeck/soulseek/soulseek_client.dart';
import 'package:sidedeck/state/admin.dart';
import 'package:sidedeck/automix/set_flow.dart';
import 'package:sidedeck/automix/set_order.dart';
import 'package:sidedeck/automix/transition_style.dart';
import 'package:sidedeck/state/app_mode.dart';
import 'package:sidedeck/ui/admin_dialog.dart';
import 'package:sidedeck/ui/admin_hub.dart';
import 'package:sidedeck/ui/enter_view.dart';
import 'package:sidedeck/state/dj_controller.dart';
import 'package:sidedeck/state/expiry.dart';
import 'package:sidedeck/state/library_controller.dart';
import 'package:sidedeck/engine/mix_data.dart';
import 'package:sidedeck/cloud/drive_upload.dart';
import 'package:sidedeck/state/legends.dart';
import 'package:sidedeck/ui/export_sheet.dart';
import 'package:sidedeck/ui/remix_finder_page.dart';
import 'package:sidedeck/ui/storage_cleanup_page.dart';
import 'package:sidedeck/state/dislikes.dart';
import 'package:sidedeck/state/ratings.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/owned_picks.dart';
import 'package:sidedeck/suggest/harmony.dart';
import 'package:sidedeck/state/screen_brightness.dart';
import 'package:sidedeck/state/playlist_store.dart';
import 'package:sidedeck/state/set_playlist.dart';
import 'package:sidedeck/state/last_play.dart';
import 'package:sidedeck/state/starred.dart';
import 'package:sidedeck/suggest/dj_picks.dart';
import 'package:sidedeck/suggest/dj_suggest.dart';
import 'package:sidedeck/suggest/dj_lists.dart';
import 'package:sidedeck/suggest/tiktok.dart';
import 'package:sidedeck/ui/artist_map_page.dart';
import 'package:sidedeck/suggest/label_picks.dart';
import 'package:sidedeck/suggest/stream_source.dart';
import 'package:sidedeck/suggest/auto_fetch.dart';
import 'package:sidedeck/suggest/genres.dart';
import 'package:sidedeck/suggest/shazam_watcher.dart';
import 'package:sidedeck/suggest/suggest_service.dart';
import 'package:sidedeck/ui/appearance_page.dart';
import 'package:sidedeck/ui/equaliser_view.dart';
import 'package:sidedeck/ui/explore_page.dart';
import 'package:sidedeck/ui/finder_host_library.dart';
import 'package:sidedeck/ui/milkdrop_view.dart';
import 'package:sidedeck/ui/photo_gallery_page.dart';
import 'package:sidedeck/ui/projector_page.dart';
import 'package:sidedeck/ui/request_filters.dart';
import 'package:sidedeck/ui/screenshot_import.dart';
import 'package:sidedeck/wishlist/wishlist.dart';
import 'package:sidedeck/theme/sidedeck_theme.dart';
import 'package:sidedeck/theme/theme_settings.dart';

Color get _bg => SideDeckTheme.pageBg;
Color get _panel => SideDeckTheme.panel;
Color get _green => SideDeckTheme.accentA;
Color get _dim => SideDeckTheme.muted;

/// Kinds of vocal worth asking for in each genre (name, words to look for).
const _vocalTypes = <String, List<(String, List<String>)>>{
  'House': [('Diva / female', ['diva', 'female', 'feat']), ('Soulful / gospel', ['soul', 'gospel', 'choir']), ('Chopped vocal', ['chop', 'sample', 'edit']), ('Male', ['male', 'vs'])],
  'US house': [('Diva / female', ['diva', 'female', 'feat']), ('Soulful / gospel', ['soul', 'gospel', 'choir']), ('Chopped vocal', ['chop', 'sample', 'edit']), ('Male', ['male', 'vs'])],
  'Minimal': [('Sparse vocal', ['vocal', 'feat']), ('Chopped vocal', ['chop', 'sample', 'edit']), ('Spoken', ['spoken', 'voice'])],
  '2000s house': [('Diva / female', ['diva', 'female', 'feat']), ('Soulful / gospel', ['soul', 'gospel', 'choir']), ('Chopped vocal', ['chop', 'sample', 'edit']), ('Male', ['male', 'vs'])],
  'Garage': [('MC', ['mc', 'vs']), ('Female R&B vocal', ['female', 'r&b', 'feat']), ('Vocal VIP', ['vip', 'vocal', 'vox'])],
  'Drum & bass': [('MC', ['mc']), ('Soulful', ['soul', 'feat']), ('Ragga', ['ragga', 'dancehall'])],
  'Jungle': [('MC', ['mc']), ('Ragga', ['ragga', 'dancehall', 'reggae'])],
  'Techno': [('Spoken / chant', ['spoken', 'chant', 'voice']), ('Sampled', ['sample', 'vocal'])],
  'Trance': [('Female trance vocal', ['feat', 'female', 'vocal']), ('Uplifting anthem', ['anthem', 'uplifting'])],
  'Hip hop': [('Rap', ['rap', 'mc']), ('Sung hooks', ['feat', 'ft'])],
  'Soul & R&B': [('Female', ['female', 'feat']), ('Male', ['male']), ('Gospel / choir', ['gospel', 'choir'])],
  'Northern soul': [('Female', ['female', 'feat']), ('Male', ['male']), ('Girl group', ['girls', 'supremes', 'group'])],
  'Disco & funk': [('Diva', ['diva', 'feat']), ('Group vocals', ['band', 'group'])],
  'Reggae & dub': [('Toasting / MC', ['mc', 'toast']), ('Roots singing', ['roots', 'feat'])],
};
const _vocalDefault = <(String, List<String>)>[('Female', ['female', 'feat']), ('Male', ['male']), ('Choir / gospel', ['choir', 'gospel']), ('Spoken', ['spoken', 'voice'])];

class _Vibe {
  const _Vibe(this.label, this.genres, {this.bands = false});
  final String label;
  final List<String> genres;
  final bool bands;
}

const _vibes = <_Vibe>[
  _Vibe('House', ['house', 'deep house', 'tech house', 'minimal house', 'microhouse']),
  _Vibe('2000s house', ['electro house', 'french house', 'filter house', 'funky house', 'vocal house', 'tribal house', 'progressive house']),
  _Vibe('Minimal', ['minimal house', 'microhouse', 'minimal tech house', 'minimal deep tech', 'deep minimal', 'romanian minimal', 'click house', 'minimal dub', 'minimal funk', 'minimal progressive', 'minimal techno', 'dub techno']),
  _Vibe('US house', ['west coast house', 'new york house', 'new jersey house', 'chicago house', 'detroit house', 'philly house', 'miami house', 'american progressive house', 'acid house', 'hip house']),
  _Vibe('Garage', ['uk garage', 'speed garage', '2-step', 'garage house']),
  _Vibe('Techno', ['techno', 'minimal techno']),
  _Vibe('Hard techno', ['hard techno', 'hardcore']),
  _Vibe('Trance', ['trance', 'progressive trance']),
  _Vibe('Psytrance', ['psytrance', 'goa trance']),
  _Vibe('Drum & bass', ['drum and bass', 'liquid drum and bass', 'liquid funk', 'neurofunk', 'jump up', 'techstep', 'darkstep', 'hardstep', 'jazzstep', 'funkstep', 'tech funk', 'drumfunk', 'crossbreed', 'deep drum and bass', 'atmospheric drum and bass', 'ambient drum and bass', 'intelligent drum and bass', 'dancefloor drum and bass', 'rolling drum and bass', 'minimal drum and bass', 'jazz drum and bass', 'dark drum and bass', 'heavy drum and bass', 'dub drum and bass', 'future drum and bass', 'drumstep', 'sambass', 'halftime drum and bass', 'breakcore']),
  _Vibe('Jungle', ['jungle']),
  _Vibe('Breaks', ['breakbeat', 'big beat']),
  _Vibe('Dubstep & grime', ['dubstep', 'grime']),
  _Vibe('Electro', ['electro']),
  _Vibe('Disco & funk', ['disco', 'nu disco', 'funk']),
  _Vibe('Hip hop', ['hip hop', 'boom bap']),
  _Vibe('Soul & R&B', ['soul', 'r&b']),
  _Vibe('Northern soul', ['northern soul', 'modern soul', 'motown', 'popcorn soul', 'crossover soul', 'rare soul', 'stomper', 'mod soul', 'detroit soul', 'chicago soul', 'philly soul']),
  _Vibe('Reggae & dub', ['reggae', 'dub', 'dancehall', 'ska', 'rocksteady', 'roots reggae', 'lovers rock', 'two tone', 'ragga', 'digital dancehall', 'uk dub', 'rockers', 'steppers']),
  _Vibe('Afrobeats', ['afrobeats', 'amapiano']),
  _Vibe('Chill out', ['chillout', 'downtempo house', 'lounge']),
  _Vibe('Glitch', ['glitch', 'glitch hop', 'glitch pop', 'glitch techno', 'glitchcore', 'idm', 'clicks and cuts', 'experimental electronic']),
  _Vibe('Jazz', ['jazz', 'acid jazz']),
  _Vibe('Rock & indie', ['indie rock', 'rock', 'alternative'], bands: true),
  _Vibe('Punk & metal', ['punk', 'metal'], bands: true),
  _Vibe('Goth & post-punk', ['post punk', 'goth', 'new wave'], bands: true),
  // Added later, so at the end: saved picks are positions in this list.
  _Vibe('Downtempo', ['downtempo', 'trip hop']),
  _Vibe('Ambient', ['ambient', 'dark ambient', 'ambient techno', 'ambient house']),
  // The playa sound: rolling, melodic, uplifting progressive house.
  _Vibe('Burning Man house', ['progressive house', 'melodic house and techno', 'melodic techno', 'organic house', 'melodic deep house', 'playa tech']),
];

/// The order the genre buttons are shown in: Burning Man house by House, the
/// chill ones together.
final List<int> _vibeOrder = () {
  final order = [for (var i = 0; i < _vibes.length; i++) i];
  final late = [for (final l in const ['Downtempo', 'Ambient']) _vibes.indexWhere((v) => v.label == l)];
  order.removeWhere(late.contains);
  order.insertAll(order.indexOf(_vibes.indexWhere((v) => v.label == 'Chill out')) + 1, late);
  final playa = _vibes.indexWhere((v) => v.label == 'Burning Man house');
  order.remove(playa);
  order.insert(order.indexOf(_vibes.indexWhere((v) => v.label == 'House')) + 1, playa);
  return order;
}();

/// The whole app for someone who has never used it: pick what you like, tap
/// Start, music plays and mixes by itself.
class SimpleView extends StatefulWidget {
  const SimpleView({super.key, required this.dj, required this.library});

  final DjController dj;
  final LibraryController library;

  @override
  State<SimpleView> createState() => _SimpleViewState();
}

const _firstTracks = 3;
const _ahead = 3; // tracks kept waiting after the one playing

class _SimpleViewState extends State<SimpleView> with WidgetsBindingObserver {
  // Which Booth button is selected (sheet open or just pressed), and how long
  // fetches usually take, for the wait estimate shown on the buttons.
  String? _sel;
  // Controls at the top of the phone (notification shade, lock screen).
  static const _np = MethodChannel('beatdeck/nowplaying');
  String _npSig = '';
  bool _npAsked = false;

  void _npUpdate(DjController dj) {
    final on = dj.automixOn;
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    final n = d.loaded ? _cleanNames(d) : (artist: '', title: '');
    final sig = '$on|${n.title}|${n.artist}|${dj.automixPaused}';
    if (sig == _npSig) return;
    _npSig = sig;
    if (!on) {
      _np.invokeMethod<void>('hide').catchError((_) {});
      return;
    }
    if (!_npAsked) {
      _npAsked = true;
      Permission.notification.request().catchError((_) => PermissionStatus.denied);
    }
    _np.invokeMethod<void>('update', {'title': n.title, 'artist': n.artist, 'playing': !dj.automixPaused}).catchError((_) {});
  }

  Future<dynamic> _npAction(MethodCall c) async {
    if (c.method != 'action' || !mounted) return null;
    final dj = widget.dj;
    switch (c.arguments) {
      case 'PAUSE':
        if (!dj.automixPaused) dj.automixPauseToggle();
      case 'PLAY':
        if (dj.automixPaused) dj.automixPauseToggle();
      case 'NEXT':
        _skip();
      case 'SWAP':
        _dislikeNow();
    }
    return null;
  }
  DateTime? _flashUntil;
  Timer? _btnTick;
  DateTime? _busySince;
  double _avgWait = 45;

  String? _waitText() {
    final since = _busySince;
    if (since == null) return null;
    final left = _avgWait - DateTime.now().difference(since).inSeconds;
    return left > 3 ? '~${left.round()}s' : 'soon';
  }

  /// Highlight a button while its sheet is open.
  Future<void> _selSheet(String label, String title, Widget body) async {
    setState(() => _sel = label);
    await _sheet(title, body);
    if (mounted) setState(() => _sel = null);
  }

  /// Flash a button for a moment after a one-shot press.
  void _flash(String label, VoidCallback f) {
    f();
    setState(() {
      _sel = label;
      _flashUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    });
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && _sel == label) setState(() {
            _sel = null;
            _flashUntil = null;
          });
    });
  }

  String? _pressNote;
  DateTime? _noteUntil;

  /// A one-shot orb press: highlight it and show a countdown on the visuals.
  void _press(String label, String? note, VoidCallback f, {int secs = 3}) {
    f();
    final until = DateTime.now().add(Duration(seconds: secs));
    setState(() {
      _sel = label;
      _pressNote = note;
      _noteUntil = note == null ? null : until;
      _flashUntil = until;
    });
    Future<void>.delayed(Duration(seconds: secs), () {
      if (mounted && _sel == label) {
        setState(() {
          _sel = null;
          _flashUntil = null;
          _pressNote = null;
          _noteUntil = null;
        });
      }
    });
  }

  /// The Booth panel is pulled up to the top, where the labels over the
  /// visuals would sit on its buttons and track name.
  bool _drawerUp = false;

  Widget _noteBadge() {
    if (_drawerUp) return const SizedBox.shrink();
    String? t;
    final until = _noteUntil;
    if (_pressNote != null && until != null) {
      final left = until.difference(DateTime.now()).inSeconds + 1;
      t = '$_pressNote  ${left < 0 ? 0 : left}s';
    }
    if (AutoFetch.instance.manualBusy) {
      t = 'Finding a track  ${_waitText() ?? ''}';
    }
    if (t == null) return const SizedBox.shrink();
    return Positioned(
      top: 10,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(20), border: Border.all(color: SideDeckTheme.accentA)),
            child: Text(t, style: TextStyle(color: SideDeckTheme.accentA, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        ),
      ),
    );
  }

  Timer? _keepAhead;
  DateTime _lastAsk = DateTime.fromMillisecondsSinceEpoch(0);
  bool _showChooser = false; // on the genre screen while music plays
  bool _welcome = true; // the pitch screen between the splash and home
  bool _introLoaded = false;
  bool _introDone = true;
  final _slUser = TextEditingController();
  final _slPass = TextEditingController();
  bool _signing = false;
  String _signNote = '';
  bool _tiktokOpen = false;
  String? _awaiting; // 'soundcloud' or 'spotify': waiting for a copied link
  bool _importing = false;
  final Set<int> _picked = {0};
  bool _starting = false;
  final _artist = TextEditingController();
  final _track = TextEditingController();
  final _reqGenre = TextEditingController();
  final _reqBpm = ValueNotifier<RangeValues?>(null);
  final _reqMoods = <String>{};
  double _intensity = 0;
  int _scene = 0; // 0 any, 1 mainstream, 2 underground
  int _vocal = 0; // 0 any, 1 vocals, 2 instrumental
  bool _anyStyle = false; // any genre that suits the mood and tempo
  int _energy = -1; // the mood slider, 0 sleep to 100 epic; -1 any
  int _mood = 0; // 0 whatever, 1 sad .. 4 happy (by musical key)
  bool _genresOpen = false;
  bool _optionsOpen = false;
  bool _djOpen = false;
  bool _labelOpen = false;
  final _labelName = TextEditingController();
  final _labelArtists = ValueNotifier<List<String>>(const []);
  final _djLabels = ValueNotifier<List<String>>(const []);
  final _djYear = ValueNotifier<YearRange>(anyYears);
  bool _makeOpen = false;
  final _setAsk = TextEditingController();
  final _djName = TextEditingController();
  final Set<String> _typesOn = {}; // vocal types chosen ("Genre|Type")
  final Set<String> _subOff = {}; // sub-genres switched off
  int _decade = 0; // 0 = any year, else the first year of the decade
  bool _bpmAny = true;

  /// The mood wins: a set BPM is only used while no mood is chosen.
  bool get _useBpm => !_bpmAny && _energy < 0;
  bool _fetchOn = true; // download new tracks from Soulseek as the set runs
  RangeValues _bpm = const RangeValues(120, 130);
  String _note = '';
  int _run = 0;
  LastPlay? _last; // where the set was when the app last closed
  LastPlay? _resume; // set while Start is picking that up again
  Timer? _lastTick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _np.setMethodCallHandler(_npAction);
    LogUpload.watchPlay(() => widget.dj.automixOn && !widget.dj.automixPaused);
    milkdropArtSink = (b) {
      if (widget.dj.automixOn) _np.invokeMethod<void>('art', b).catchError((_) {});
    };
    _btnTick = Timer.periodic(const Duration(seconds: 1), (_) {
      final busy = AutoFetch.instance.manualBusy;
      if (busy && _busySince == null) _busySince = DateTime.now();
      if (!busy && _busySince != null) {
        final el = DateTime.now().difference(_busySince!).inSeconds;
        if (el >= 5 && el <= 300) _avgWait = _avgWait * 0.6 + el * 0.4;
        _busySince = null;
      }
      if (mounted && (busy || _flashUntil != null)) setState(() {});
    });
    AutoFetch.instance.inUse = (path) =>
        widget.dj.deck(0).path == path || widget.dj.deck(1).path == path || widget.dj.automixUpcoming.contains(path);
    _restore();
    LastPlay.load().then((p) {
      if (mounted) setState(() => _last = p);
    }).catchError((_) {});
    _lastTick = Timer.periodic(const Duration(seconds: 5), (_) => _saveLast());
    SlskSetup.cleared.addListener(_sayCleared);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeRoute());
    // Read artist and genre from each file's tags so the Booth can show them.
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) widget.library.readTags();
    });
    // A minute after opening, quietly scan any track that has no saved mixing data yet.
    Future.delayed(const Duration(seconds: 60), () {
      if (mounted) widget.library.prepareForMixing();
    });
    Starred.instance.load();
    Legends.instance.load();
    AutoFetch.instance.loadSources();
    StyleSettings.instance.load();
    _loadIntro();
    MixSettings.instance.load();
    _keepAhead = Timer.periodic(const Duration(seconds: 8), (_) {
      _flushDeletes();
      if (widget.dj.playlistActive) {
        // Playing a list: only the next three tracks are made ready.
        final up = widget.dj.automixUpcoming;
        for (final q in up.take(3)) {
          MacSync.instance.prefetch(q);
        }
        return;
      }
      if (!widget.dj.macLeft) {
        // Mac tracks come first: no fetching while any are left.
        if (_fetchOn) {
          _styleFallback();
          _driftGenres();
          _refill();
        }
        _libraryFallback();
      }
      _autoDedupe();
      _autoClean();
    });
  }

  GenreDrift? _drift;
  List<String> _driftFrom = const []; // your genres, to go back to
  List<String> _driftSet = const []; // what the drift last chose
  String? _driftPath;

  /// With "Mix up genres smoothly" on, steps to a related genre every few
  /// tracks. Choosing a genre yourself starts again from there.
  void _driftGenres() {
    final dj = widget.dj;
    final af = AutoFetch.instance;
    final on = MixSettings.instance.drift && dj.automixOn && !af.djMode;
    if (_drift != null && (!on || !listEquals(af.genres, _driftSet))) {
      if (!on && listEquals(af.genres, _driftSet)) _playFrom(_driftFrom);
      _drift = null;
    }
    if (!on) return;
    final path = dj.deck(dj.automixPlayingDeck.clamp(0, 1)).path;
    if (path == null || path == _driftPath) return;
    _driftPath = path;
    if (_drift == null) {
      final start = [...af.genres, af.genre].where((g) => relatedGenres(g).isNotEmpty);
      if (start.isEmpty) return;
      _drift = GenreDrift(start.first.toLowerCase(), every: 6);
      _driftFrom = [...af.genres];
      _driftSet = [...af.genres];
    }
    final next = _drift!.onTrack();
    if (next == null) return;
    _playFrom(next);
    _driftSet = next;
    DebugLog.add('simple', 'moving from ${next.first} to ${next.last}');
    unawaited(_addRelatedArtist(_nameOf(path).artist));
  }

  void _playFrom(List<String> genres) {
    if (genres.isEmpty) return;
    final af = AutoFetch.instance;
    af.genres = [...genres];
    af.genre = genres.last;
    af.pinned = true;
    if (!_bpmAny) return;
    var lo = 999.0, hi = 0.0;
    for (final grp in genreGroups) {
      for (final g in grp.$2) {
        if (genres.contains(g.name)) {
          lo = math.min(lo, g.min);
          hi = math.max(hi, g.max);
        }
      }
    }
    if (hi > 0) {
      af.bpmMin = lo;
      af.bpmMax = hi;
    }
  }

  /// One track by an artist close to the one playing.
  Future<void> _addRelatedArtist(String artist) async {
    if (artist.isEmpty || !soulseek.online) return;
    try {
      final close = (await ArtistMap.closestTracks(artist)).take(6).toList()..shuffle();
      if (!mounted || !widget.dj.automixOn || close.isEmpty) return;
      AutoFetch.instance.enqueueTracks([Suggestion(close.first.$1, close.first.$2, 0, 'Like $artist')], widget.library);
    } catch (_) {} // the genre picks carry on
  }

  Future<void> _loadStyle() => StyleSettings.instance.load();
  DateTime _lastStyle = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLib = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDedupe = DateTime.now().subtract(const Duration(minutes: 9, seconds: 30)); // first sweep ~30 s after start

  /// Deletes extra copies of songs already in the library, every 10 minutes.
  /// Never touches a track that is playing or waiting, or a starred one.
  Future<void> _autoDedupe() async {
    if (!mounted || DateTime.now().difference(_lastDedupe).inMinutes < 10) return;
    _lastDedupe = DateTime.now();
    final dj = widget.dj;
    final busy = <String>{
      for (var i = 0; i < 2; i++)
        if (dj.deck(i).path != null) dj.deck(i).path!,
      ...dj.automixUpcoming,
    };
    final extras = widget.library
        .duplicateTracks()
        .where((t) => !busy.contains(t.path) && Ratings.instance.starsOf(t.path) == 0)
        .toList();
    if (extras.isEmpty) return;
    final n = await widget.library.deleteTracks(extras);
    DebugLog.add('library', 'auto-deleted $n duplicate track${n == 1 ? '' : 's'} already in the library');
  }
  DateTime _lastClean = DateTime.now().subtract(const Duration(minutes: 4, seconds: 30)); // first pass ~30 s after start
  bool _cleaning = false;

  /// Deletes extra copies of tracks already in the library, from the phone.
  /// Never touches a track that is loaded on a deck or waiting in the queue,
  /// a starred track, or a track with a different length (another mix).
  // Tracks to delete from the phone as soon as no deck is using them.
  final Set<String> _pendingDelete = {};

  Future<void> _flushDeletes() async {
    if (_pendingDelete.isEmpty || !mounted) return;
    final dj = widget.dj;
    final inUse = {for (var i = 0; i < 2; i++) if (dj.deck(i).path != null) dj.deck(i).path!};
    final ready = _pendingDelete.where((p) => !inUse.contains(p)).toList();
    if (ready.isEmpty) return;
    final tracks = [for (final t in widget.library.tracks) if (ready.contains(t.path)) t];
    _pendingDelete.removeAll(ready);
    if (tracks.isEmpty) return;
    final n = await widget.library.deleteTracks(tracks);
    DebugLog.add('library', 'deleted $n track${n == 1 ? '' : 's'} from the phone on request');
    if (mounted) setState(() {});
  }

  /// Delete a track even if it is playing or waiting: a playing one is skipped
  /// first and deleted once it has faded out; a waiting one leaves the queue.
  void _deleteNow(String path) {
    final dj = widget.dj;
    Dislikes.instance.add(path);
    dj.automixRemove(path);
    _pendingDelete.add(path);
    final playingDeck = dj.automixPlayingDeck.clamp(0, 1);
    if (dj.automixOn && dj.deck(playingDeck).path == path) {
      final msg = dj.automixSkip(playingDeck);
      if (msg != null) _toast(msg);
    }
    _flushDeletes();
  }

  /// Hold a row in the Booth queue: take it out of the queue, or delete it.
  Future<void> _queueMenu(String path, {bool playing = false}) async {
    final nm = _nameOf(path);
    final starred = Ratings.instance.starsOf(path) > 0;
    final pick = await showDialog<String>(
      context: context,
      builder: (dc) => SimpleDialog(
        title: Text(tidyName(nm.title, artist: nm.artist), maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          if (!playing) SimpleDialogOption(onPressed: () => Navigator.pop(dc, 'blend'), child: const Text('Play next, then blend it in by hand')),
          if (!playing) SimpleDialogOption(onPressed: () => Navigator.pop(dc, 'now'), child: const Text('Play next and blend now')),
          if (!playing) SimpleDialogOption(onPressed: () => Navigator.pop(dc, 'queue'), child: const Text('Remove from the queue')),
          if (playing) SimpleDialogOption(onPressed: () => Navigator.pop(dc, 'skip'), child: const Text('Skip it (keep the file)')),
          if (!starred) SimpleDialogOption(onPressed: () => Navigator.pop(dc, 'delete'), child: Text(playing ? 'Skip it and delete from the phone' : 'Delete from the phone')),
          if (starred) Padding(padding: EdgeInsets.fromLTRB(24, 8, 24, 8), child: Text('Starred, so it cannot be deleted. Un-star it first.', style: TextStyle(color: _dim))),
        ],
      ),
    );
    if (!mounted || pick == null) return;
    final dj = widget.dj;
    if (pick == 'blend') {
      if (!dj.manualMixStart(prefer: path)) {
        _toast('Wait for the current mix to finish.');
      } else {
        _toast('Loading it. Then move the blend slider at the bottom.');
      }
    } else if (pick == 'now') {
      final msg = dj.automixSkip(dj.automixPlayingDeck, prefer: path, blend: 30);
      if (msg != null) _toast(msg);
    } else if (pick == 'queue') {
      if (!dj.automixRemove(path)) _toast('That one is being mixed in right now.');
    } else if (pick == 'skip') {
      final msg = dj.automixSkip(dj.automixPlayingDeck);
      if (msg != null) _toast(msg);
    } else if (pick == 'delete') {
      _deleteNow(path);
      _toast('Deleted.');
    }
  }

  Future<void> _autoClean() async {
    if (!mounted || _cleaning || DateTime.now().difference(_lastClean).inMinutes < 5) return;
    _cleaning = true;
    _lastClean = DateTime.now();
    try {
      final dj = widget.dj;
      final busy = <String>{
        for (var i = 0; i < 2; i++)
          if (dj.deck(i).path != null) dj.deck(i).path!,
        ...dj.automixUpcoming,
      };
      final dups = widget.library
          .duplicateTracks()
          .where((t) => !busy.contains(t.path) && Ratings.instance.starsOf(t.path) == 0)
          .toList();
      if (dups.isEmpty) return;
      final n = await widget.library.deleteTracks(dups);
      if (n > 0) DebugLog.add('library', 'auto-clean: deleted $n duplicate track${n == 1 ? '' : 's'} from the phone');
    } catch (_) {
    } finally {
      _cleaning = false;
    }
  }

  /// Nothing downloaded and waiting? Play something from the library: the
  /// track whose key mixes best with the one playing (and a close tempo).
  void _libraryFallback() {
    final dj = widget.dj;
    if (!mounted || !dj.automixOn || dj.automixUpcoming.isNotEmpty) return;
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    if (!d.loaded || d.duration <= 0) return;
    final left = d.duration - d.position;
    final st = StyleSettings.instance;
    final styleActive = st.mode != 0 && st.chosen().isNotEmpty;
    // My style gets the first go; the library steps in when time is short.
    if (left > (styleActive ? 45 : 90)) return;
    if (DateTime.now().difference(_lastLib).inSeconds < 25) return;
    _lastLib = DateTime.now();
    // Only genres you picked; any genre only when the track is nearly over.
    final best = _bestByKey(dj, d);
    if (best == null) return;
    DebugLog.add('simple', 'nothing waiting: playing library track ${_nameOf(best).title} (best key match)');
    dj.automixAllow(best);
    dj.automixAppend(best);
  }

  /// The track whose key (and tempo) mixes best with what is playing: tracks
  /// already waiting in the queue and the whole library compete. Honours the
  /// genre, vocal, mood, year and tempo settings.
  /// A track is one of the genres you picked.
  bool _pickedGenreOk(DjController dj, String path) {
    final picked = AutoFetch.instance.genres;
    return picked.isEmpty || isPickedGenre(dj.genreOf?.call(path) ?? '', picked);
  }

  String? _bestByKey(DjController dj, DeckState d, {Set<String> exclude = const {}, bool pickedOnly = true}) {
    final cur = d.key >= 0 ? CamelotKey.fromIndex(d.key) : null;
    final bpm = d.bpm > 1 ? d.bpm * d.rate : 0.0;
    final byPath = {for (final t in widget.library.tracks) t.path: t};
    final pool = <String, LibraryTrack?>{
      ...byPath,
      for (final u in dj.automixUpcoming) u: byPath[u],
    };
    String? best;
    var bestScore = -1e9;
    final rnd = math.Random();
    pool.forEach((path, t) {
      if (path == d.path || exclude.contains(path) || Dislikes.instance.hasPath(path)) return;
      final waiting = dj.automixUpcoming.contains(path);
      if (!waiting && dj.playedRecently(path)) return;
      if (!File(path).existsSync() || !dj.automixFits(path)) return;
      if (pickedOnly && !_pickedGenreOk(dj, path)) return;
      final tt = t ?? byPath[path];
      var score = 0.0;
      final tk = tt?.key == null ? null : CamelotKey.fromIndex(tt!.key!);
      score += (cur != null && tk != null) ? keyMatch(cur, tk).score.toDouble() : 35;
      final tb = tt?.bpm ?? 0;
      if (bpm > 0 && tb > 1) score -= ((tb - bpm).abs() / bpm * 100).clamp(0, 40).toDouble();
      if (waiting) score += 8; // already downloaded and ready
      score += rnd.nextDouble() * 6;
      if (score > bestScore) {
        bestScore = score;
        best = path;
      }
    });
    return best;
  }

  /// X button: this track is not for me. Drop it for good and bring in the
  /// best-fitting track right away.
  void _dislikeNow() {
    final dj = widget.dj;
    dj.armSkipBrake();
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    final path = d.path;
    if (path != null) Dislikes.instance.add(path);
    final ex = {if (path != null) path};
    final best = _bestByKey(dj, d, exclude: ex);
    if (best == null) {
      _toast('Not for you. Looking for another...');
      final msg = dj.automixSkip(dj.automixPlayingDeck);
      if (msg != null) _toast(msg);
      return;
    }
    final n = _nameOf(best);
    _toast('Swapping in ${n.artist.isEmpty ? '' : '${n.artist} - '}${n.title}');
    final msg = dj.automixReplaceNow(best);
    if (msg != null) _toast(msg);
  }

  /// When there is nothing else to play next, play music in the style of the
  /// starred tracks: first from the library, else related artists from Deezer.
  Future<void> _styleFallback({bool force = false}) async {
    final dj = widget.dj;
    final st = StyleSettings.instance;
    final stars = st.chosen();
    if (!mounted || !dj.automixOn) return;
    if (stars.isEmpty) {
      if (force) {
        st.lastNote.value = 'Star some tracks first. My style copies their sound.';
        _toast(st.lastNote.value);
      }
      return;
    }
    if (!force && st.mode == 0) return; // off
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    if (!force) {
      // A My style track is already playing or waiting: one at a time.
      final af = AutoFetch.instance;
      if (af.manualPending > 0 || af.isStyleRun) return;
      if (af.isStyle(d.path ?? '') || dj.automixUpcoming.any(af.isStyle)) return;
      // Needs an open slot in the queue (the queue is normally kept full, so
      // waiting for it to be empty meant My style never ran).
      if (dj.automixUpcoming.length >= _ahead) return;
      final gap = st.mode == 1 ? 3 : st.everyMin;
      if (DateTime.now().difference(_lastStyle).inMinutes < gap) return;
    }
    _lastStyle = DateTime.now();
    final genres = {for (final t in stars) if (t.genre.isNotEmpty) t.genre.toLowerCase()};
    final artists = {for (final t in stars) t.artist.toLowerCase()};
    final useGenre = st.matchGenre && genres.isNotEmpty;
    final bpms = [for (final t in stars) if (t.bpm > 0) t.bpm]..sort();
    final mid = st.bpmFrom > 0 ? (st.bpmFrom + st.bpmTo) ~/ 2 : (bpms.isEmpty ? 0 : bpms[bpms.length ~/ 2]);
    final playBpm = (dj.automixOn && dj.automixPlayingDeck >= 0) ? dj.deck(dj.automixPlayingDeck).bpm : 0.0;
    final local = <LibraryTrack>[
      for (final t in widget.library.tracks)
        if (!dj.playedRecently(t.path) &&
            // Close to what is playing (no half/double-time jumps like 91 -> 175).
            (playBpm <= 1 || t.bpm == null || t.bpm! <= 0 || (t.bpm! - playBpm).abs() <= playBpm * 0.12) &&
            !((dj.vocalMode?.call() ?? 0) != 0 &&
                vocalClash(t.path.split(RegExp(r'[\\/]')).last, dj.vocalMode!.call())) &&
            File(t.path).existsSync() &&
            (!useGenre ||
                genres.contains((t.genre.isNotEmpty ? t.genre : (dj.genreOf?.call(t.path) ?? '')).toLowerCase()) ||
                artists.contains(t.artist.toLowerCase())) &&
            (st.bpmFrom > 0
                ? (t.bpm == null || t.bpm! <= 0 || (t.bpm! >= st.bpmFrom && t.bpm! <= st.bpmTo))
                : (mid == 0 || t.bpm == null || t.bpm! <= 0 || (t.bpm! - mid).abs() <= mid * st.bpmTol / 100)))
          t,
    ]..shuffle();
    final starKeys = {for (final t in stars) '${t.artist}|${t.title}'.toLowerCase()};
    local.sort((a, b) {
      final sa = starKeys.contains('${a.artist}|${a.title}'.toLowerCase()) ? 1 : 0;
      final sb = starKeys.contains('${b.artist}|${b.title}'.toLowerCase()) ? 1 : 0;
      return sa - sb; // tracks you have not starred yet come first
    });
    if (local.isNotEmpty) {
      st.lastNote.value = 'Playing from your library: ${local.first.artist.isEmpty ? '' : '${local.first.artist} - '}${local.first.title}';
      DebugLog.add('simple', 'nothing waiting: playing a library track in the style of your starred ones');
      dj.automixAllow(local.first.path);
      AutoFetch.instance.markStyle(local.first.path);
      if (force) {
        dj.automixPlayTrack(local.first.path);
      } else {
        dj.automixAppend(local.first.path);
      }
      return;
    }
    if (!st.download || !soulseek.online) {
      DebugLog.add('simple', 'my style: nothing in library fits and downloads are ${!st.download ? 'off' : 'offline (Soulseek not connected)'}');
      if (force) {
        st.lastNote.value = !st.download ? 'Nothing in your library fits. Turn on downloads in My style.' : 'Soulseek is not connected yet, so I cannot fetch new music.';
        _toast(st.lastNote.value);
      }
      return;
    }
    if (AutoFetch.instance.running && !force) return;
    final rnd = math.Random();
    final seed = stars[rnd.nextInt(stars.length)];
    DebugLog.add('simple', 'looking for artists like ${seed.artist} (adventure ${st.adventure})');
    st.lastNote.value = 'Looking for music like ${seed.artist.isEmpty ? seed.title : seed.artist}...';
    var found = await SuggestService().styleTracks(seed.artist);
    // Adventurous: go one step further out, to artists related to those.
    if (st.adventure >= 2 && found.isNotEmpty) {
      final hop = found[rnd.nextInt(found.length)].artist;
      final more = await SuggestService().styleTracks(hop);
      if (more.isNotEmpty) found = more;
    }
    if (st.adventure == 0) {
      // Close to home: the starred artists' own other tracks come first.
      found = [...found.where((t) => artists.contains(t.artist.toLowerCase())), ...found];
    } else {
      // Further out: skip artists already starred so it is new music.
      final fresh = found.where((t) => !artists.contains(t.artist.toLowerCase())).toList();
      if (fresh.length >= 3) found = fresh;
    }
    found = found.where((t) => !starKeys.contains('${t.artist}|${t.title}'.toLowerCase())).toList();
    if (found.isEmpty || !mounted) {
      st.lastNote.value = 'Could not find anything new like ${seed.artist}. Will try again.';
      DebugLog.add('simple', 'my style: no suggestions for ${seed.artist}');
      if (force) _toast(st.lastNote.value);
      _lastStyle = DateTime.now().subtract(const Duration(minutes: 2));
      return;
    }
    final pick = found.take(3).toList();
    st.lastNote.value = 'Fetching: ${pick.map((t) => '${t.artist} - ${t.title}').join(', ')}';
    if (force) dj.armPlayNext();
    AutoFetch.instance.enqueueTracks(pick, widget.library, style: true);
  }

  /// Keeps 3 tracks waiting after the one playing, whatever happens: when
  /// fewer are ready and nothing is being fetched, ask for another.
  void _refill() {
    final dj = widget.dj;
    final af = AutoFetch.instance;
    if (!mounted || !dj.automixOn) return;
    if (dj.automixUpcoming.length >= _ahead) return;
    if (af.running || af.manualPending > 0 || !soulseek.online) return;
    if (DateTime.now().difference(_lastAsk).inSeconds < 7) return;
    _lastAsk = DateTime.now();
    final pool = af.genres.isNotEmpty ? af.genres : [af.genre];
    final g = af.hold.pick(pool, DateTime.now());
    DebugLog.add('simple', 'only ${dj.automixUpcoming.length} of $_ahead tracks waiting: fetching another ($g)');
    dj.onNeedTrack?.call('', 0, null, '', g);
  }

  @override
  void dispose() {
    milkdropArtSink = null;
    _btnTick?.cancel();
    _keepAhead?.cancel();
    widget.dj.setSpectrumOn(false);
    WidgetsBinding.instance.removeObserver(this);
    _slUser.dispose();
    _slPass.dispose();
    _artist.dispose();
    _track.dispose();
    _djName.dispose();
    _labelName.dispose();
    _labelArtists.dispose();
    _djLabels.dispose();
    _lastTick?.cancel();
    SlskSetup.cleared.removeListener(_sayCleared);
    _djYear.dispose();
    _setAsk.dispose();
    _reqGenre.dispose();
    _reqBpm.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaiting != null) _offerClipboard();
    if (state == AppLifecycleState.resumed) _takeRoute();
    if (state != AppLifecycleState.resumed) _saveLast();
  }

  void _sayCleared() {
    final note = SlskSetup.cleared.value;
    if (mounted && note != null) _toast(note);
  }

  void _saveLast() {
    final dj = widget.dj;
    if (!dj.automixOn || _starting || dj.automixPlayingDeck < 0) return;
    final d = dj.deck(dj.automixPlayingDeck);
    final path = d.path;
    if (path == null || path.isEmpty || d.position < 1) return;
    final p = LastPlay(path, d.position, dj.automixUpcoming.take(30).toList());
    _last = p;
    p.save().catchError((_) {});
  }

  /// Starts the set again on the track and at the point where it stopped.
  Future<void> _pickUp() async {
    if (_starting || _last == null) return;
    _resume = _last;
    await _start();
    _resume = null;
  }

  /// The "carry on" button, when there is something to carry on with.
  Widget _pickUpButton() {
    final p = _last;
    if (p == null || widget.dj.automixOn || !File(p.path).existsSync()) return const SizedBox.shrink();
    final found = widget.library.tracks.where((t) => t.path == p.path);
    final name = tidyName(found.isEmpty ? p.path.split('/').last : found.first.title);
    final at = '${p.position ~/ 60}:${(p.position.toInt() % 60).toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FilledButton.icon(
        onPressed: _starting ? null : _pickUp,
        icon: const Icon(Ph.playArrow, size: 24),
        label: Text('Pick up where you left off\n$name  ·  $at', maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  Future<void> _prepareTracks() async {
    _toast('Checking your tracks…');
    final n = await widget.library.prepareForMixing();
    if (!mounted) return;
    _toast(n == 0 ? 'Every track is already scanned (${MixData.instance.count} saved).' : 'Scanned $n tracks and saved them for mixing.');
  }

  /// Everything this app downloaded to the phone, ready to send to Google Drive.
  Future<void> _uploadDownloads() async {
    final dirs = <String>{SlskSetup.dirFor(widget.library)};
    if (SlskSetup.fallback.isNotEmpty) dirs.add(SlskSetup.fallback);
    final mine = widget.library.tracks
        .where((t) => dirs.any((d) => d.isNotEmpty && t.path.startsWith(d)))
        .toList();
    if (!mounted) return;
    if (mine.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No downloaded music found on this phone yet.')));
      return;
    }
    await showExportSheet(context, mine, lib: widget.library);
  }

  /// SortedApp (the launcher) can ask for The Booth when its now-playing card is tapped.
  Future<void> _takeRoute() async {
    String? r;
    try {
      r = await const MethodChannel('sidedeck/audio').invokeMethod<String>('takeLaunchRoute');
    } catch (_) {}
    if (r == 'booth' && mounted) {
      setState(() => _showChooser = !widget.dj.automixOn);
    }
  }

  bool _isLink(String t, String kind) =>
      kind == 'soundcloud' ? t.contains('soundcloud.com') : (t.contains('spotify.com') || t.startsWith('spotify:'));

  /// Back from SoundCloud or Spotify: if they copied a playlist link, offer it.
  Future<void> _offerClipboard() async {
    final kind = _awaiting;
    if (kind == null || _importing) return;
    if (kind == 'tiktok') {
      var copied = '';
      try {
        copied = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      } catch (_) {}
      final post = RegExp(r'https?://[^\s]*tiktok\.com/\S+').firstMatch(copied)?.group(0);
      if (post == null || !mounted) return;
      _awaiting = null;
      await _tikTokTune(post);
      return;
    }
    String text = '';
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    } catch (_) {}
    final link = RegExp(r'(https?://\S+|spotify:\S+)').firstMatch(text)?.group(0) ?? '';
    if (link.isEmpty || !_isLink(link, kind) || !mounted) return;
    _awaiting = null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import this playlist?'),
        content: Text(link, maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok == true) await _importLink(kind, link);
  }

  Future<void> _importLink(String kind, String link) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final ctl = WishListController();
      await Future<void>.delayed(const Duration(milliseconds: 300)); // let saved lists load first
      final good = kind == 'soundcloud' ? await ctl.importSoundCloud(link) : await ctl.importLink(link);
      if (!good || ctl.lists.isEmpty) {
        _toast(ctl.message ?? 'Could not import that link.');
        return;
      }
      final l = ctl.lists.first;
      if (ctl.message != null) _toast(ctl.message!);
      if (mounted) await _showPlaylist(l);
    } catch (e) {
      DebugLog.add('simple', 'import failed: $e');
      _toast('Could not import that link.');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Tracks of an imported playlist: tap one to play it, or fetch them all.
  Future<void> _showPlaylist(WishList l) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: SideDeckTheme.panel,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (ctx, scroll) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('Tap a track to play it.', style: TextStyle(color: Color(0xFFB4B0A8))),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextButton.icon(
              icon: const Icon(Ph.download),
              label: Text('Download all ${l.items.length}'),
              onPressed: () {
                AutoFetch.instance.enqueueTracks(
                    [for (final i in l.items) Suggestion(i.artist, i.title, 0, 'Your playlist')], widget.library);
                SlskKeeper.instance.setEnabled(true);
                SlskSetup.setAutoFetchForAutomix(true);
                Navigator.pop(ctx);
                _toast('Finding all ${l.items.length} tracks, one after another.');
              },
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: scroll,
              itemCount: l.items.length,
              itemBuilder: (_, i) {
                final it = l.items[i];
                return ListTile(
                  title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: it.artist.isEmpty ? null : Text(it.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Ph.playArrow),
                  onTap: () {
                    Navigator.pop(ctx);
                    _playFromList(it);
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  void _playFromList(WishItem it) {
    _artist.text = it.artist;
    _track.text = it.title;
    if (widget.dj.automixOn) {
      _requestNow();
    } else {
      _start();
    }
  }

  Future<void> _importScreenshots() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final lines = await ScreenshotImport.pickAndRead();
      if (!mounted) return;
      if (lines.isEmpty) {
        _toast('No song names found. Try a clearer screenshot of the playlist.');
        return;
      }
      final text = await ScreenshotImport.review(context, lines);
      if (text == null || text.trim().isEmpty || !mounted) return;
      final ctl = WishListController();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!await ctl.importText('Screenshot playlist', text, source: 'Screenshot')) {
        _toast(ctl.message ?? 'No songs found.');
        return;
      }
      if (mounted) await _showPlaylist(ctl.lists.first);
    } catch (e) {
      DebugLog.add('simple', 'screenshot import failed: $e');
      _toast('Could not read that screenshot.');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openSaved() async {
    final ctl = WishListController();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    if (ctl.lists.isEmpty) {
      _toast('No imported playlists yet.');
      return;
    }
    final l = await showDialog<WishList>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Imported playlists'),
        children: [
          for (final x in ctl.lists)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, x),
              child: Text('${x.name} (${x.items.length})'),
            ),
        ],
      ),
    );
    if (l != null && mounted) await _showPlaylist(l);
  }

  /// Opens TikTok on posts for the chosen genre; a copied post link is read
  /// on the way back.
  Future<void> _openTikTok() async {
    final url = TikTok.tagPage(_picked.isEmpty ? '' : _vibes[_picked.first].label);
    var ok = false;
    try {
      ok = (await const MethodChannel('sidedeck/audio').invokeMethod<bool>('openUrl', {'url': url})) ?? false;
    } catch (_) {}
    if (!ok) {
      _toast('Could not open TikTok.');
      return;
    }
    _awaiting = 'tiktok';
    _toast('On a post you like, tap Share, then Copy link, and come back here.');
  }

  Future<void> _pasteTikTok() async {
    String copied = '';
    try {
      copied = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (_) {}
    final post = RegExp(r'https?://[^\s]*tiktok\.com/\S+').firstMatch(copied)?.group(0);
    if (post == null) {
      _toast('Copy a TikTok post link first (Share, then Copy link).');
      return;
    }
    await _tikTokTune(post);
  }

  /// Names the tune in a TikTok post and offers to play or get it.
  Future<void> _tikTokTune(String link) async {
    _toast('Finding the tune…');
    TikTokTune? tune;
    try {
      tune = await TikTok.read(link);
    } catch (e) {
      DebugLog.add('simple', 'TikTok read failed: $e');
    }
    if (!mounted) return;
    final t = tune;
    if (t == null) {
      _toast('TikTok would not say what the tune is.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.original ? 'No song name' : t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: Text(
            t.original
                ? "This post uses ${t.artist.isEmpty ? "the poster's" : "${t.artist}'s"} own sound, so TikTok has no song to name.${t.caption.isEmpty ? '' : '\n\nThe caption: ${t.caption}'}"
                : t.artist,
            maxLines: 8,
            overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          if (!t.original) TextButton(onPressed: () => _listen(ctx, t.artist, t.title), child: const Text('Listen')),
          if (!t.original)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _getSuggested([(t.artist, t.title)]);
              },
              child: const Text('Get it'),
            ),
        ],
      ),
    );
  }

  Future<void> _openAndWait(String kind) async {
    final url = kind == 'soundcloud' ? 'https://soundcloud.com/' : 'https://open.spotify.com/';
    var ok = false;
    try {
      ok = (await const MethodChannel('sidedeck/audio').invokeMethod<bool>('openUrl', {'url': url})) ?? false;
    } catch (_) {}
    if (!ok) {
      _toast('Could not open it.');
      return;
    }
    _awaiting = kind;
    _toast('Open a playlist, tap Share, then Copy link, and come back here.');
  }

  Future<void> _pasteDialog() async {
    final c = TextEditingController();
    final link = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste a playlist link'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'SoundCloud or Spotify link')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Import')),
        ],
      ),
    );
    if (link == null || link.isEmpty) return;
    await _importLink(link.contains('soundcloud.com') ? 'soundcloud' : 'spotify', link);
  }

  Widget _importBox() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Import a playlist', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('Open it, tap Share, Copy link, then come back. Then pick a track to play.',
          style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.only(bottom: 8),
          title: Text('How do I import a playlist?', style: TextStyle(fontSize: 14, color: SideDeckTheme.accentB)),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('SoundCloud', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('1. Tap the Open SoundCloud button below. It opens SoundCloud.\n'
                '2. Open a playlist (sign in if it asks).\n'
                '3. Tap the Share button on the playlist.\n'
                '4. Tap Copy link.\n'
                '5. Come back to BeatDeck. It asks "Import this playlist?". Tap Import.\n'
                '6. Your tracks appear in a list. Tap one to play it, or tap Download all.',
                style: TextStyle(color: Color(0xFFB8B3AA))),
            SizedBox(height: 10),
            Text('Spotify', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('1. Tap the Open Spotify button below.\n'
                '2. Open a playlist, tap the three dots, then Share, then Copy link.\n'
                '3. Come back to BeatDeck and tap Import.\n'
                'The playlist must be public.',
                style: TextStyle(color: Color(0xFFB8B3AA))),
            SizedBox(height: 10),
            Text('Easiest: a screenshot', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('Open the playlist in any app, take a screenshot (more than one if it is long), '
                'come back, tap "From a screenshot" and choose them. Check the list it reads, then tap Import.',
                style: TextStyle(color: Color(0xFFB8B3AA))),
            SizedBox(height: 10),
            Text('Nothing happened?', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('Tap "Paste a link", paste the link you copied, then Import. '
                'SoundCloud only lets us read the first few tracks of a big playlist.',
                style: TextStyle(color: Color(0xFFB8B3AA))),
          ],
        ),
      ),
      ListenableBuilder(
        listenable: widget.library,
        builder: (_, __) {
          final lib = widget.library;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(
              onPressed: lib.loading ? null : lib.pickFolder,
              icon: const Icon(Ph.folderOpen),
              label: Text(lib.folderPath == null || lib.folderPath!.isEmpty
                  ? 'Use my own music folder'
                  : 'My music: ${lib.folderPath!.split('/').last} (${lib.tracks.length} tracks). Change'),
            ),
          );
        },
      ),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _importing ? null : () => _openAndWait('soundcloud'),
            icon: const Icon(Ph.cloud),
            label: const Text('Open SoundCloud'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _importing ? null : () => _openAndWait('spotify'),
            icon: const Icon(Ph.libraryMusic),
            label: const Text('Open Spotify'),
          ),
        ),
      ]),
      SizedBox(
        width: double.infinity,
        child: FilledButton.tonalIcon(
          onPressed: _importing ? null : _importScreenshots,
          icon: const Icon(Ph.imageSearch),
          label: const Text('From a screenshot'),
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton(onPressed: _importing ? null : _pasteDialog, child: Text(_importing ? 'Importing…' : 'Paste a link')),
        TextButton(onPressed: _importing ? null : _openSaved, child: const Text('My playlists')),
      ]),
    ]);
  }

  Future<void> _loadIntro() async {
    try {
      final p = await SharedPreferences.getInstance();
      _introDone = p.getBool('simple_intro_v1') ?? false;
      _slUser.text = p.getString('slsk_user') ?? '';
    } catch (_) {}
    if (mounted) setState(() => _introLoaded = true);
  }

  Future<void> _finishIntro() async {
    try {
      await (await SharedPreferences.getInstance()).setBool('simple_intro_v1', true);
    } catch (_) {}
    if (mounted) setState(() => _introDone = true);
  }

  /// Sign in to Soulseek with the name and password typed (a new name is
  /// created by the server the first time), or make a login for them.
  Future<void> _signIn({required bool make}) async {
    if (_signing) return;
    if (make) {
      try {
        final p = await SharedPreferences.getInstance();
        await p.remove('slsk_user');
        await p.remove('slsk_pass');
      } catch (_) {}
      await _ensureAccount();
      final p = await SharedPreferences.getInstance();
      _slUser.text = p.getString('slsk_user') ?? '';
      _slPass.text = p.getString('slsk_pass') ?? '';
    }
    final u = _slUser.text.trim(), pw = _slPass.text;
    if (u.isEmpty || pw.isEmpty) {
      setState(() => _signNote = 'Type a name and a password, or tap "Make one for me".');
      return;
    }
    setState(() {
      _signing = true;
      _signNote = 'Signing in…';
    });
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('slsk_user', u);
      await p.setString('slsk_pass', pw);
      soulseek.manualDisconnect = false;
      await SlskKeeper.instance.setEnabled(true);
      await soulseek.connect(u, pw);
      for (var i = 0; i < 30 && !soulseek.online && (soulseek.error ?? '').isEmpty; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (soulseek.online) {
        await _finishIntro();
      } else {
        setState(() => _signNote = (soulseek.error ?? '').isNotEmpty
            ? '${soulseek.error}\nTry a different name, or tap "Make one for me".'
            : 'Could not connect. Check your internet and try again.');
      }
    } finally {
      if (mounted) setState(() => _signing = false);
    }
  }

  Widget _intro() {
    Widget step(IconData i, String t, String d) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, color: SideDeckTheme.accentA),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text(d, style: const TextStyle(color: Color(0xFFB8B3AA))),
              ]),
            ),
          ]),
        );
    return ListView(children: [
      const SizedBox(height: 12),
      const Text('BEATDECK', style: TextStyle(fontFamily: SideDeckTheme.label, fontSize: 40, fontWeight: FontWeight.w700, letterSpacing: 3)),
      const SizedBox(height: 6),
      const Text('Finds the music, fetches it, mixes it.',
          style: TextStyle(color: Color(0xFFB8B3AA))),
      const SizedBox(height: 20),
      step(Ph.public, 'Music comes from Soulseek',
          'A free file-sharing network run by music fans. You need a Soulseek login to use it. It is free and takes seconds.'),
      step(Ph.tune, 'Pick what you like',
          'Choose genres, speed and intensity, or ask for a specific artist or track.'),
      step(Ph.download, 'First time: 3 tracks download first',
          'The first start waits until 3 tracks have arrived, so the mix never runs dry. Keep the app open.'),
      step(Ph.skipNext, 'Skip and Stop',
          'Skip moves to the next track. Stop ends the set. Tell Ben what you think.'),
      const SizedBox(height: 8),
      const Text('Soulseek login', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      TextField(
        controller: _slUser,
        autocorrect: false,
        enabled: !_signing,
        decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _slPass,
        obscureText: true,
        enabled: !_signing,
        decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 4),
      const Text('New name? Just choose one: it is created the first time you sign in.',
          style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      const SizedBox(height: 12),
      SizedBox(
        height: 52,
        child: FilledButton(
          onPressed: _signing ? null : () => _signIn(make: false),
          child: Text(_signing ? 'Signing in…' : 'Sign in', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
      ),
      TextButton(
        onPressed: _signing ? null : () => _signIn(make: true),
        child: const Text('Make one for me'),
      ),
      if (_signNote.isNotEmpty)
        Text(_signNote, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFE0A080))),
    ]);
  }

  bool get _hasRequest => _artist.text.trim().isNotEmpty || _track.text.trim().isNotEmpty;

  /// Fetch exactly what they typed and play it next.
  void _requestNow() {
    final a = _artist.text.trim(), t = _track.text.trim();
    if (a.isEmpty && t.isEmpty) {
      _requestByStyle();
      return;
    }
    AutoFetch.instance.request(Suggestion(a, t, 0, 'your request'), widget.library);
    FocusManager.instance.primaryFocus?.unfocus();
    _toast('Looking for ${[a, t].where((x) => x.isNotEmpty).join(' - ')}. It plays next when it arrives.');
  }

  /// Lists tracks of the picked genres in the set's playlist, downloaded or
  /// not.
  Future<void> _suggestForSet(String name, List<String> genres, double? lo, double? hi) async {
    try {
      final found = <Suggestion>[];
      for (final g in genres.take(4)) {
        found.addAll(await SuggestService().underground(g, bpmMin: lo, bpmMax: hi, want: 10));
        if (found.length >= 24) break;
      }
      await SetPlaylist.suggest(name, [
        for (final s in found)
          if (!Dislikes.instance.hasTrack(s.artist, s.title)) (s.artist, s.title),
      ]);
    } catch (e) {
      DebugLog.add('simple', 'set suggestions failed: $e');
    }
  }

  Widget _makeSetBox() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Make me a set', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _djName,
        builder: (_, v, __) => v.text.trim().isEmpty
            ? const SizedBox.shrink()
            : Text('Uses what ${v.text.trim()} would play (the DJ below)', style: const TextStyle(fontSize: 14, color: Color(0xFFB8B3AA))),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _setAsk,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _makeSet(),
        decoration: const InputDecoration(
            labelText: 'Type or say it', hintText: '1hr Burning Man set', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: _makeSet, icon: const Icon(Ph.playlistAdd, size: 18), label: const Text('Make it')),
    ]);
  }

  /// The tracks on the phone that suit [vibe], with what is known for ordering.
  List<(FlowTrack, int)> _setPool(_Vibe vibe, double lo, double hi) {
    final words = [...vibe.genres, if (vibe.label == 'Burning Man house') 'melodic house'];
    return [
      for (final t in widget.library.tracks)
        if ((t.bpm ?? 0) >= lo - 2 &&
            (t.bpm ?? 0) <= hi + 2 &&
            File(t.path).existsSync() &&
            !Dislikes.instance.hasTrack(t.artist, t.title) &&
            isPickedGenre(widget.dj.genreOf?.call(t.path) ?? t.genre, words))
          (FlowTrack(t.path, bpm: t.bpm!, key: t.key == null || t.key! < 0 ? null : CamelotKey.fromIndex(t.key!), artist: t.artist), t.durationMs),
    ];
  }

  /// "Make me a 1hr Burning Man set": saves an ordered playlist, and fetches
  /// more when there is not enough on the phone to fill the time.
  Future<void> _makeSet() async {
    final asked = _setAsk.text.trim();
    final req = SetRequest.parse(asked, [for (final v in _vibes) v.label]);
    // A DJ filled in below decides the set, unless the request names a style.
    final dj = _djName.text.trim();
    if (dj.isNotEmpty && req.style == null) {
      await _makeDjSet(dj, req);
      return;
    }
    final vibe = req.style != null
        ? _vibes.firstWhere((v) => v.label == req.style)
        : (_picked.isEmpty ? null : _vibes[_picked.first]);
    if (vibe == null) {
      _toast('Say a style, for example "1hr Burning Man set".');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    var lo = 999.0, hi = 0.0;
    for (final grp in genreGroups) {
      for (final g in grp.$2) {
        if (vibe.genres.contains(g.name)) {
          lo = math.min(lo, g.min);
          hi = math.max(hi, g.max);
        }
      }
    }
    if (hi == 0) {
      lo = 60;
      hi = 200;
    }
    final now = DateTime.now();
    final name = SetPlaylist.nameFor(['${vibe.label} set · ${req.minutes} min'], at: now);
    var set = orderSet(_setPool(vibe, lo, hi), req.minutes, req.arc);
    String? id;
    if (set.paths.isNotEmpty) id = await SetPlaylist.save(name, set.paths);
    final shortBy = req.minutes * 60 - set.seconds;
    if (shortBy > 0) unawaited(_fillSet(vibe, lo, hi, req, name, id, (shortBy / 270).ceil()));
    if (!mounted) return;
    final play = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: Text(set.paths.isEmpty
            ? 'Nothing suitable on the phone yet. Suggestions are being added to the playlist in your Library, and downloading.'
            : '${set.paths.length} tracks, about ${(set.seconds / 60).round()} min, saved to your Library.'
                '${shortBy > 0 ? '\n\nThat is short of ${req.minutes} min, so more are downloading. They are added in order as they arrive.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Close')),
          if (set.paths.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Play it now')),
        ],
      ),
    );
    if (play == true && mounted) await _playSet(set.paths);
  }

  /// The tracks on the phone that are among [theirs], ready for ordering.
  List<(FlowTrack, int)> _djPool(List<Suggestion> theirs) {
    return [
      for (final t in widget.library.tracks)
        if (File(t.path).existsSync() &&
            !Dislikes.instance.hasTrack(t.artist, t.title) &&
            !SetPlaylist.removed.contains(t.path) &&
            theirs.any((s) => SetPlaylist.isSameTrack(s.artist, s.title, '${t.artist} ${t.title} ${t.path.split('/').last}')))
          (
            FlowTrack(t.path, bpm: (t.bpm ?? 0) > 0 ? t.bpm! : 124, key: t.key == null || t.key! < 0 ? null : CamelotKey.fromIndex(t.key!), artist: t.artist),
            t.durationMs
          ),
    ];
  }

  /// The DJ's tracks and their related producers' on the phone, 3 to 7, as
  /// many as fill [minutes].
  List<(FlowTrack, int)> _djBlend(List<Suggestion> own, List<Suggestion> related, int minutes) {
    final mine = _djPool(own)..shuffle();
    final ids = {for (final p in mine) p.$1.path};
    final others = [for (final p in _djPool(related)) if (!ids.contains(p.$1.path)) p]..shuffle();
    final out = <(FlowTrack, int)>[];
    var ms = 0;
    for (final p in DjPicks.blend(mine, others)) {
      if (ms >= minutes * 60000) break;
      out.add(p);
      ms += p.$2;
    }
    return out;
  }

  /// A set around the DJ in the DJ section, from their era: 30% their own
  /// tracks and remixes, 70% related producers.
  Future<void> _makeDjSet(String dj, SetRequest req) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final year = _djYear.value;
    _toast('Finding $dj and related producers. This can take a minute…');
    AutoFetch.instance.beginDj(dj);
    final List<Suggestion> own, related;
    final String era;
    try {
      final got = await DjPicks().split(dj, year: year.$2, from: year.$1);
      own = [for (final s in got.own) if (!Dislikes.instance.hasTrack(s.artist, s.title)) s];
      related = [for (final s in got.related) if (!Dislikes.instance.hasTrack(s.artist, s.title)) s];
      era = got.to == 0 ? '' : '${got.from} to ${got.to}';
    } catch (e) {
      AutoFetch.instance.leaveDj();
      DebugLog.add('simple', 'DJ set failed: $e');
      if (mounted) _toast('Could not search for $dj.');
      return;
    }
    if (!mounted) return;
    final found = [...own, ...related];
    if (found.isEmpty) {
      AutoFetch.instance.leaveDj();
      _toast('Nothing found for $dj. Check the spelling or try another year.');
      return;
    }
    final name = SetPlaylist.nameFor(['$dj set · ${req.minutes} min'], at: DateTime.now());
    final pool = _djBlend(own, related, req.minutes);
    var set = orderSet(pool, req.minutes, req.arc);
    var id = await SetPlaylist.save(name, set.paths);
    final onPhone = [for (final p in pool) p.$1.path];
    List<Suggestion> absent(List<Suggestion> l) => [
          for (final s in l)
            if (!widget.library.tracks.any((t) => SetPlaylist.isSameTrack(s.artist, s.title, '${t.artist} ${t.title} ${t.path.split('/').last}'))) s,
        ];
    // Fetched in the same 3 to 7 pattern; whatever is left over comes after.
    final gone = (own: absent(own), related: absent(related));
    final mixed = DjPicks.blend(gone.own, gone.related);
    final missing = [...mixed, for (final s in [...gone.own, ...gone.related]) if (!mixed.contains(s)) s];
    if (id != null) await SetPlaylist.setWanted(id, [for (final s in missing) (s.artist, s.title)]);
    final shortBy = req.minutes * 60 - set.seconds;
    final need = shortBy > 0 ? math.min((shortBy / 270).ceil() + 2, missing.length) : 0;
    await _ensureAccount();
    soulseek.manualDisconnect = false;
    await SlskKeeper.instance.setEnabled(true);
    AutoFetch.instance.playDj(dj, missing.take(need).toList(), missing.skip(need).toList(), onPhone, widget.library);
    if (need > 0 && id != null) unawaited(_reorderDjSet(own, related, req, name, id));
    if (!mounted) return;
    final play = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: Text((set.paths.isEmpty
                ? 'None of these tracks are on the phone yet. They are downloading now and appear in this playlist in your Library.'
                : '${set.paths.length} tracks, about ${(set.seconds / 60).round()} min, saved to your Library.'
                    '${shortBy > 0 ? '\n\nThat is short of ${req.minutes} min, so more are downloading. They are added in order as they arrive.' : ''}') +
            '\n\nAim: 30% $dj, 70% related producers${era.isEmpty ? '' : ', from $era'}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Close')),
          if (set.paths.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Play it now')),
        ],
      ),
    );
    if (play == true && mounted) await _playSet(set.paths);
  }

  /// Keeps the DJ set's playlist in order as downloads land, for 30 minutes.
  Future<void> _reorderDjSet(List<Suggestion> own, List<Suggestion> related, SetRequest req, String name, String id) async {
    var count = _djBlend(own, related, req.minutes).length;
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(seconds: 30));
      final pool = _djBlend(own, related, req.minutes);
      if (pool.length == count) continue;
      count = pool.length;
      final set = orderSet(pool, req.minutes, req.arc);
      if (await SetPlaylist.save(name, set.paths, id: id) == null) return; // you deleted it
      if (set.seconds >= req.minutes * 60) return;
    }
  }

  Future<void> _playSet(List<String> paths) async {
    final dj = widget.dj;
    await MixSettings.instance.load();
    if (!dj.automixOn) {
      await dj.startAutomix(paths,
          fadeSeconds: MixSettings.instance.fade,
          startOffsetSeconds: MixSettings.instance.offset,
          arc: FlowArc.off,
          lengthMinutes: MixSettings.instance.length,
          style: MixSettings.instance.style);
      MixSettings.instance.apply(dj);
    }
    final msg = dj.automixPlaylist(paths);
    if (msg != null) {
      _toast(msg);
    } else if (mounted) {
      setState(() => _showChooser = false);
    }
  }

  /// Downloads what a set is missing and re-orders its playlist as they land,
  /// for up to 30 minutes.
  Future<void> _fillSet(_Vibe vibe, double lo, double hi, SetRequest req, String name, String? id, int need) async {
    try {
      await _ensureAccount();
      soulseek.manualDisconnect = false;
      await SlskKeeper.instance.setEnabled(true);
      final found = <Suggestion>[];
      for (final g in vibe.genres.take(3)) {
        if (found.length >= need + 3) break;
        found.addAll(await SuggestService().underground(g, bpmMin: lo, bpmMax: hi, want: need + 3 - found.length));
      }
      if (found.isEmpty) return;
      id ??= await SetPlaylist.save(name, const []);
      if (id != null) await SetPlaylist.setWanted(id, [for (final s in found) (s.artist, s.title)]);
      AutoFetch.instance.enqueueTracks(found, widget.library);
      var count = _setPool(vibe, lo, hi).length;
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(seconds: 30));
        final pool = _setPool(vibe, lo, hi);
        if (pool.length == count) continue;
        count = pool.length;
        final set = orderSet([for (final p in pool) if (!SetPlaylist.removed.contains(p.$1.path)) p], req.minutes, req.arc);
        final saved = await SetPlaylist.save(name, set.paths, id: id);
        if (saved == null) return; // you deleted it
        id = saved;
        if (set.seconds >= req.minutes * 60) return;
      }
    } catch (e) {
      DebugLog.add('simple', 'set fill failed: $e');
    }
  }

  Widget _djBox() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('What would this DJ play?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      TextField(
        controller: _djName,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _playLikeDj(),
        decoration: const InputDecoration(labelText: 'DJ name', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      // A listener, so it also redraws inside the Request sheet.
      ValueListenableBuilder<YearRange>(
        valueListenable: _djYear,
        builder: (_, years, __) => Row(children: [
          const Expanded(child: Text('Years they played it')),
          YearRangeButton(value: years, onChanged: (v) => _djYear.value = v),
        ]),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: _playLikeDj, icon: const Icon(Ph.search, size: 18), label: const Text('Get their kind of tracks')),
      _nameChips(_djLabels, 'Labels they release on', (label) {
        _labelName.text = label;
        setState(() => _labelOpen = true);
        _searchLabel();
      }),
    ]);
  }

  /// Names found by a search, as buttons. Redraws inside sheets too.
  Widget _nameChips(ValueNotifier<List<String>> names, String title, void Function(String) onTap) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: names,
      builder: (_, list, __) => list.isEmpty
          ? const SizedBox.shrink()
          : ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text('$title (${list.length})', style: const TextStyle(fontSize: 14)),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              expandedAlignment: Alignment.centerLeft,
              children: [
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final n in list) ActionChip(label: Text(n), onPressed: () => onTap(n)),
                ]),
              ],
            ),
    );
  }

  Widget _labelBox() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('What is on this record label?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      TextField(
        controller: _labelName,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _searchLabel(),
        decoration: const InputDecoration(labelText: 'Record label', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: _searchLabel, icon: const Icon(Ph.search, size: 18), label: const Text('Find artists and tracks')),
      _nameChips(_labelArtists, 'Artists on the label', (artist) {
        _djName.text = artist;
        setState(() => _djOpen = true);
        _playLikeDj();
      }),
    ]);
  }

  /// Looks a label up: shows its artists, saves its tracks as a playlist and
  /// fetches a few of the newest.
  Future<void> _searchLabel() async {
    final name = _labelName.text.trim();
    if (name.isEmpty) {
      _toast("Type a record label's name first.");
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _labelArtists.value = const [];
    _toast('Researching $name…');
    try {
      final found = await LabelPicks().tracks(name);
      if (!mounted) return;
      if (found.isEmpty) {
        _toast('No releases found for $name. Check the spelling.');
        return;
      }
      _labelArtists.value = LabelPicks.artistsOf(found).take(14).toList();
      final keep = [
        for (final t in found)
          if (!Dislikes.instance.hasTrack(t.artist, t.title)) (t.artist, t.title),
      ].take(120).toList();
      final list = '$name · label picks';
      await SetPlaylist.saveSuggestions(list, keep,
          [for (final t in widget.library.tracks) (t.path, '${t.artist} ${t.title} ${t.path.split('/').last}')]);
      await _ensureAccount();
      soulseek.manualDisconnect = false;
      await SlskKeeper.instance.setEnabled(true);
      final picks = (keep.take(30).toList()..shuffle()).take(8).toList();
      AutoFetch.instance.enqueueTracks([for (final p in picks) Suggestion(p.$1, p.$2, 0, 'Like $name')], widget.library);
      _toast('Getting ${picks.length} from $name. ${keep.length} tracks are in the playlist "$list".');
    } catch (e) {
      DebugLog.add('simple', 'label search failed: $e');
      if (mounted) _toast('Could not search for $name. Try again in a minute.');
    }
  }

  /// A long list of DJs for each genre and sub-genre; tap one to get their
  /// kind of tracks.
  Future<void> _pickDj() async {
    final labels = [for (final i in _vibeOrder) _vibes[i].label];
    var genre = _picked.isEmpty ? labels.first : _vibes[_picked.first].label;
    var sub = ''; // '' is the whole genre
    var find = '';
    Future<List<String>>? tagged;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final subs = _vibes.firstWhere((v) => v.label == genre).genres;
        final main = djLists[genre] ?? const <String>[];
        bool hit(String n) => n.toLowerCase().contains(find.toLowerCase());
        Widget row(String n) => ListTile(dense: true, title: Text(n, style: const TextStyle(fontSize: 16)), onTap: () => Navigator.pop(ctx, n));
        Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)));
        return SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.85,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(children: [
                  DropdownButton<String>(
                    isExpanded: true,
                    value: genre,
                    items: [for (final l in labels) DropdownMenuItem(value: l, child: Text(l))],
                    onChanged: (v) => setS(() {
                      genre = v!;
                      sub = '';
                      tagged = null;
                    }),
                  ),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: sub,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All of this genre')),
                      for (final g in subs) DropdownMenuItem(value: g, child: Text(g)),
                    ],
                    onChanged: (v) => setS(() {
                      sub = v!;
                      tagged = sub.isEmpty ? null : artistsTagged(sub);
                    }),
                  ),
                  TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Ph.search, size: 18), hintText: 'Search the list', isDense: true),
                    onChanged: (v) => setS(() => find = v),
                  ),
                ]),
              ),
              Expanded(
                child: FutureBuilder<List<String>>(
                  future: tagged,
                  builder: (_, got) {
                    final niche = sub.isEmpty ? const <String>[] : [for (final n in got.data ?? const <String>[]) if (hit(n)) n];
                    final liked = sub.isEmpty && find.isEmpty
                        ? suggestDjs([for (final i in _picked) _vibes[i].label], scene: _scene)
                        : const <String>[];
                    return ListView(children: [
                      if (liked.isNotEmpty) ...[
                        ExpansionTile(
                          title: const Text('Suggested for your settings'),
                          children: [for (final n in liked) row(n)],
                        ),
                        head(genre),
                      ],
                      if (sub.isNotEmpty) ...[
                        head(got.connectionState == ConnectionState.waiting ? 'Looking up $sub…' : (niche.isEmpty ? 'Nobody found tagged $sub' : 'Known for $sub')),
                        for (final n in niche) row(n),
                        head('More from $genre'),
                      ],
                      for (final n in main)
                        if (hit(n) && !niche.contains(n)) row(n),
                    ]);
                  },
                ),
              ),
            ]),
          ),
        );
      }),
    );
    if (chosen == null || !mounted) return;
    _djName.text = chosen;
    setState(() => _djOpen = true);
    await _playLikeDj();
  }

  /// A map of similar artists; the one chosen there is searched like a DJ.
  Future<void> _artistMap({String? at}) async {
    AppMode.hold(); // stays upright while typing
    final chosen = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => ArtistMapPage(
              start: at ?? _djName.text.trim(),
              onCentre: (name) => _mapCentre = name,
              onGenre: _chooseGenre,
              year: _djYear,
              library: widget.library,
              genres: [for (final i in _vibeOrder) (_vibes[i].label, _vibes[i].genres)],
              genre: _picked.isEmpty ? '' : _vibes[_picked.first].label,
            )));
    AppMode.release();
    if (!mounted) return;
    setState(() => _mapTurn++);
    if (chosen == null) return;
    await _playLike(chosen);
  }

  /// A genre picked on the map is what Start plays too.
  void _chooseGenre(String label) {
    final i = _vibes.indexWhere((v) => v.label == label);
    if (i < 0) return;
    setState(() {
      _picked
        ..clear()
        ..add(i);
      _anyStyle = false;
    });
    AutoFetch.instance.leaveDj();
    _toast('Start will now play $label.');
  }

  /// The picked genres that have nothing at the BPM you set (counting half and
  /// double time). Empty when all is well.
  List<String> _bpmClash() {
    if (!_useBpm || _anyStyle) return const [];
    final out = <String>[];
    for (final i in _picked) {
      var fits = false, known = false;
      for (final grp in genreGroups) {
        for (final g in grp.$2) {
          if (!_vibes[i].genres.contains(g.name)) continue;
          known = true;
          for (final k in const [0.5, 1.0, 2.0]) {
            if (g.max * k >= _bpm.start && g.min * k <= _bpm.end) fits = true;
          }
        }
      }
      if (known && !fits) out.add(_vibes[i].label);
    }
    return out;
  }

  Future<void> _playLike(String chosen) async {
    _djName.text = chosen;
    setState(() => _djOpen = true);
    await _playLikeDj();
  }

  /// Fetches a handful of tracks the named DJ would play.
  Future<void> _playLikeDj() async {
    final name = _djName.text.trim();
    if (name.isEmpty) {
      _toast("Type a DJ's name first.");
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final year = _djYear.value;
    final when = year == anyYears ? '' : ' in ${yearsText(year)}';
    _toast('Finding what $name played$when…');
    _djLabels.value = const [];
    unawaited(LabelPicks().labelsOf(name).then((l) {
      if (mounted) _djLabels.value = l;
    }));
    // Whatever the genres were fetching stops now.
    AutoFetch.instance.beginDj(name);
    try {
      var found = await DjPicks().tracks(name, year: year.$2, from: year.$1);
      if (!mounted) return;
      if (found.isEmpty) {
        // Nothing by them: the closest artists instead.
        found = [for (final t in await ArtistMap.closestTracks(name)) Suggestion(t.$1, t.$2, 0, 'Like $name')];
        if (!mounted) return;
        if (found.isNotEmpty) _toast('No tracks found for $name: getting the closest match.');
      }
      if (found.isEmpty) {
        AutoFetch.instance.leaveDj();
        _toast('Nothing found for $name$when. Check the spelling or try another year.');
        return;
      }
      // All of it goes in a playlist, so you can come back to the rest.
      final list = year == anyYears ? '$name · DJ picks' : '$name · DJ picks · ${yearsText(year)}';
      await SetPlaylist.saveSuggestions(
          list,
          [for (final s in found) if (!Dislikes.instance.hasTrack(s.artist, s.title)) (s.artist, s.title)],
          [for (final t in widget.library.tracks) (t.path, '${t.artist} ${t.title} ${t.path.split('/').last}')]);
      await _ensureAccount();
      soulseek.manualDisconnect = false;
      await SlskKeeper.instance.setEnabled(true);
      final picks = (found.take(24).toList()..shuffle()).take(8).toList();
      final playing = widget.dj.automixOn;
      if (playing) widget.dj.armPlayNext();
      final theirs = (await SetPlaylist.saved()).where((p) => p.name == list);
      AutoFetch.instance.playDj(name, picks, [for (final s in found) if (!picks.contains(s)) s],
          theirs.isEmpty ? const [] : theirs.first.paths, widget.library);
      _toast(playing
          ? 'Getting ${picks.length} tracks like $name. All ${found.length} are in the playlist "$list".'
          : 'Getting ${picks.length} tracks like $name. All ${found.length} are in the playlist "$list" in your Library.');
    } catch (e) {
      DebugLog.add('simple', 'DJ search failed: $e');
      AutoFetch.instance.leaveDj();
      if (mounted) _toast('Could not search for $name.');
    }
  }

  /// No artist or track: any one track of the genre or place, near the tempo.
  /// Plays a library track of [genre] next, if there is one. Ones not heard in
  /// the last day come first, then ones near [bpm].
  bool _playOwned(String genre, RangeValues? bpm) {
    final dj = widget.dj;
    if (!dj.automixOn) return false;
    final playing = dj.deck(dj.automixPlayingDeck.clamp(0, 1)).path;
    var pool = [
      for (final t in widget.library.tracks)
        if (t.path != playing &&
            File(t.path).existsSync() &&
            !Dislikes.instance.hasPath(t.path) &&
            ownedFits(genre,
                tag: dj.genreOf?.call(t.path) ?? t.genre,
                artist: t.artist,
                fileName: t.path.split(RegExp(r'[\\/]')).last))
          t,
    ];
    if (pool.isEmpty) return false;
    final fresh = [for (final t in pool) if (!dj.playedRecently(t.path)) t];
    if (fresh.isNotEmpty) pool = fresh;
    if (bpm != null) {
      // Half and double time count as the same speed.
      bool inRange(double b) => [b, b * 2, b / 2].any((x) => x >= bpm.start.round() - 0.5 && x <= bpm.end.round() + 0.5);
      pool = [for (final t in pool) if (t.bpm != null && inRange(t.bpm!)) t];
      // Nothing of yours at that speed: look for one instead.
      if (pool.isEmpty) return false;
    }
    final pick = pool[math.Random().nextInt(pool.length)];
    DebugLog.add('simple', 'request for $genre: playing from your library: ${_nameOf(pick.path).title}');
    dj.automixPlayNextOwned(pick.path);
    _toast('Playing ${_nameOf(pick.path).title} next, from your library.');
    return true;
  }

  Future<void> _requestByStyle() async {
    final g = requestQuery(_reqGenre.text);
    final bpm = _reqBpm.value;
    final moods = _reqMoods.toList();
    if (g.isEmpty && bpm == null && moods.isEmpty) {
      _toast('Type an artist, pick a genre or place, tap a "more of" button, or set a BPM.');
      return;
    }
    var genre = g;
    if (genre.isEmpty) {
      // Stay with what is playing.
      final d = widget.dj.deck(widget.dj.automixPlayingDeck.clamp(0, 1));
      // What you chose comes before whatever the playing file is tagged.
      final chosen = AutoFetch.instance.genres;
      genre = chosen.isNotEmpty ? chosen.first : (d.path == null ? '' : (widget.dj.genreOf?.call(d.path!) ?? ''));
      final heard = bpm != null ? (bpm.start + bpm.end) / 2 : (d.bpm > 1 ? d.bpm * d.rate : 125.0);
      if (genre.isEmpty) genre = genreForBpm(heard);
      // No steady four-on-the-floor: don't stay with a genre that has one.
      if (moods.contains('No 4/4')) genre = 'breakbeat';
    }
    final words = [for (final m in moods) if (requestMoods[m]!.isNotEmpty) requestMoods[m]!];
    final what = '${[...moods.map((m) => m.toLowerCase()), genre].join(', ')}${bpm == null ? '' : ' at ${bpm.start.round()} to ${bpm.end.round()} BPM'}';
    FocusManager.instance.primaryFocus?.unfocus();
    // A tag cannot say whether a house or techno track breaks from 4/4, so
    // with "No 4/4" only broken-beat genres come from your library.
    const broken = ['breakbeat', 'breaks', 'jungle', 'drum and bass', 'uk garage', '2-step', 'dubstep', 'grime', 'hip hop', 'trip hop', 'electro', 'big beat'];
    final fourOk = !moods.contains('No 4/4') || broken.contains(genre.toLowerCase());
    if (fourOk && g.isNotEmpty && widget.dj.automixOn) _carryOnIn(genre);
    // Your own music first: nothing to wait for, and it works without Soulseek.
    if (fourOk && _playOwned(genre, bpm)) return;
    _toast('Looking for $what. It plays next when it arrives.');
    try {
      // All the words together first; if no list matches, one fewer each time.
      var fresh = <Suggestion>[];
      for (var n = words.length; n >= (words.isEmpty ? 0 : 1) && fresh.isEmpty; n--) {
        final found = await SuggestService().underground([...words.take(n), genre].join(' '),
            bpmMin: bpm?.start.roundToDouble(), bpmMax: bpm?.end.roundToDouble(), want: 8);
        fresh = found.where((s) => !Dislikes.instance.hasTrack(s.artist, s.title)).toList()..shuffle();
      }
      if (moods.contains('Less vocals')) {
        final quiet = fresh.where((s) => !RegExp(r'vocal|feat\.?|ft\.', caseSensitive: false).hasMatch(s.title)).toList();
        if (quiet.isNotEmpty) fresh = quiet;
      }
      if (moods.contains('Less acid')) {
        fresh = fresh.where((s) => !'${s.artist} ${s.title}'.toLowerCase().contains('acid')).toList();
      }
      if (!mounted) return;
      if (fresh.isEmpty) {
        _toast('Nothing found for $what.');
        return;
      }
      DebugLog.add('simple', 'request for $what: ${fresh.first.artist} - ${fresh.first.title}');
      AutoFetch.instance.request(Suggestion(fresh.first.artist, fresh.first.title, fresh.first.bpm, 'your request'), widget.library);
    } catch (_) {
      if (mounted) _toast('Could not search for $what.');
    }
  }

  /// Shazam names a song playing around you; BeatDeck reads the result from
  /// Shazam's notification and fetches the track (and more like it).
  Future<void> _shazam() async {
    final ok = await ShazamWatcher.instance.accessGranted();
    if (!ok) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Allow Shazam link'),
          content: const Text(
              'BeatDeck needs "notification access" to see which song Shazam found. '
              'On the next screen, switch on BeatDeck Shazam, then come back.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open settings')),
          ],
        ),
      );
      if (go == true) await ShazamWatcher.instance.openAccessSettings();
      return;
    }
    await ShazamWatcher.instance.setOn(true);
    widget.dj.armPlayNext();
    var opened = false;
    try {
      opened = (await const MethodChannel('sidedeck/audio').invokeMethod<bool>('openAppByName', {'name': 'Shazam'})) ?? false;
    } catch (_) {}
    _toast(opened
        ? 'Tap Shazam to listen. When it names the song, come back: it is fetched and plays next.'
        : 'Shazam is not installed. Install it from the Play Store, then try again.');
  }

  Future<void> _soundCloud() async {
    final q = Uri.encodeQueryComponent([_artist.text.trim(), _track.text.trim()].where((x) => x.isNotEmpty).join(' '));
    final url = q.isEmpty ? 'https://soundcloud.com/discover' : 'https://soundcloud.com/search?q=$q';
    var ok = false;
    try {
      ok = (await const MethodChannel('sidedeck/audio').invokeMethod<bool>('openUrl', {'url': url})) ?? false;
    } catch (_) {}
    if (!ok) _toast('Could not open SoundCloud.');
  }

  Widget _requestBox({required bool running}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // During a set the sheet is already headed "Request a track".
      if (!running) ...[
        const Text('Want something specific?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
      ],
      TextField(
        controller: _artist,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: 'Artist', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _track,
        textInputAction: TextInputAction.done,
        // During a set, Done on the keyboard sends the request.
        onSubmitted: running ? (_) => _requestNow() : null,
        decoration: const InputDecoration(labelText: 'Track name (optional)', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      if (running) ...[
        RequestFilters(genre: _reqGenre, bpm: _reqBpm, moods: _reqMoods),
        const Text('Tap Play this next to get one track like this. Used when artist and track are empty.', style: TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: _requestNow,
          icon: const Icon(Ph.search),
          label: const Text('Play this next'),
        ),
        const SizedBox(height: 8),
      ],
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _soundCloud,
            icon: const Icon(Ph.cloud),
            label: const Text('Search SoundCloud'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _shazam,
            icon: const Icon(Ph.hearing),
            label: const Text('Shazam'),
          ),
        ),
      ]),
    ]);
  }

  Future<void> _restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      _vocal = p.getInt('simple_vocal') ?? 0;
      _mood = p.getInt('simple_mood') ?? 0;
      _anyStyle = p.getBool('simple_anystyle') ?? false;
      _energy = (p.getInt('simple_energy') ?? -1).clamp(-1, 100).toInt();
      _fetchOn = p.getBool('simple_fetch') ?? true;
      _intensity = (p.getInt('simple_intensity') ?? 0).clamp(0, 3).toDouble();
      _scene = (p.getInt('simple_scene') ?? 0).clamp(0, 2);
      _decade = p.getInt('simple_decade') ?? 0;
      _bpmAny = p.getBool('simple_bpmany') ?? true;
      final lo = p.getDouble('simple_bpm_lo'), hi = p.getDouble('simple_bpm_hi');
      if (lo != null && hi != null && lo < hi) _bpm = RangeValues(lo.clamp(70, 180).toDouble(), hi.clamp(70, 180).toDouble());
      _subOff.addAll(p.getStringList('simple_suboff') ?? const []);
      _typesOn.addAll(p.getStringList('simple_types') ?? const []);
      final s = p.getStringList('simple_vibes');
      if (s != null && s.isNotEmpty) {
        _picked
          ..clear()
          ..addAll(s.map(int.parse).where((i) => i >= 0 && i < _vibes.length));
        if (_picked.isEmpty) _picked.add(0);
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  void _toggle(int i) {
    AutoFetch.instance.leaveDj(); // picking a genre means genres again
    setState(() {
      if (_picked.contains(i)) {
        if (_picked.length > 1) _picked.remove(i);
      } else {
        // Bands and electronic never mix: picking one kind clears the other.
        _picked.removeWhere((j) => _vibes[j].bands != _vibes[i].bands);
        _picked.add(i);
      }
    });
    _savePicks();
  }

  /// The genre choice is kept as soon as you make it, not only on Start.
  void _savePicks() {
    final vibes = [for (final i in _picked) '$i'];
    final off = _subOff.toList();
    SharedPreferences.getInstance().then((p) {
      p.setStringList('simple_vibes', vibes);
      p.setStringList('simple_suboff', off);
    }).catchError((_) {});
  }

  /// A genre you asked for is your choice from now on: the front page moves to
  /// it and the set carries on in it. Places and unknown words change nothing.
  void _carryOnIn(String genre) {
    var g = genre.trim().toLowerCase();
    var i = _vibes.indexWhere((v) => v.genres.first == g);
    if (i < 0) i = _vibes.indexWhere((v) => v.genres.contains(g));
    if (i < 0) {
      // "classic roots reggae" is still roots reggae.
      i = _vibes.indexWhere((v) => v.genres.any((x) => g.endsWith(' $x')));
      if (i < 0) return;
      g = _vibes[i].genres.lastWhere((x) => g.endsWith(' $x'));
    }
    final v = _vibes[i];
    // Reggae and dub stay together; elsewhere a sub-genre narrows to itself.
    final all = v.genres.first == g || v.label == 'Reggae & dub';
    final on = all ? v.genres : [g];
    setState(() {
      _picked
        ..clear()
        ..add(i);
      _subOff
        ..removeAll(v.genres)
        ..addAll(v.genres.where((x) => !on.contains(x)));
    });
    _savePicks();
    final af = AutoFetch.instance;
    af.leaveDj();
    af.genres = [...on];
    af.genre = on.first;
    af.pinned = true;
    var lo = 999.0, hi = 0.0;
    for (final grp in genreGroups) {
      for (final x in grp.$2) {
        if (on.contains(x.name)) {
          lo = math.min(lo, x.min);
          hi = math.max(hi, x.max);
        }
      }
    }
    if (_bpmAny && hi > 0) {
      af.bpmMin = lo;
      af.bpmMax = hi;
    }
    af.save();
    DebugLog.add('simple', 'the set carries on in ${v.label}');
  }

  /// A Soulseek account made for this phone the first time, no sign-up.
  Future<void> _ensureAccount() async {
    final p = await SharedPreferences.getInstance();
    if ((p.getString('slsk_user') ?? '').isEmpty || (p.getString('slsk_pass') ?? '').isEmpty) {
      const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
      final r = math.Random.secure();
      String gen(int n) => List.generate(n, (_) => chars[r.nextInt(chars.length)]).join();
      await p.setString('slsk_user', 'bdf${gen(8)}');
      await p.setString('slsk_pass', gen(14));
    }
  }

  Future<void> _start() async {
    if (_starting) return;
    final run = ++_run;
    setState(() {
      _starting = true;
      _note = 'Getting ready…';
    });
    try {
      final vibes = [for (final i in _picked) _vibes[i]];
      final af = AutoFetch.instance;
      final genres = <String>[];
      for (final v in vibes) {
        final on = v.genres.where((g) => !_subOff.contains(g)).toList();
        for (final g in (on.isEmpty ? v.genres : on)) {
          if (!genres.contains(g)) genres.add(g);
        }
      }
      // Any style: every genre that can be played at the wanted tempo. Bands
      // stay out, as they are not mixed with electronic music.
      if (_anyStyle) {
        final want = _useBpm ? (_bpm.start, _bpm.end) : (_energy < 0 ? null : MoodScale.tempo(_energy, 115, 128));
        final ranges = {
          for (final grp in genreGroups)
            for (final g in grp.$2) g.name: (g.min, g.max),
        };
        final fits = <String>[
          for (final v in _vibes)
            if (!v.bands)
              for (final g in v.genres)
                if (want == null || (ranges[g] != null && ranges[g]!.$2 >= want.$1 && ranges[g]!.$1 <= want.$2)) g,
        ];
        if (fits.isNotEmpty) {
          genres
            ..clear()
            ..addAll(fits.toSet());
        }
      }
      // Asleep means calm music, whatever genres are picked.
      if (MoodScale.asleep(_energy)) {
        genres
          ..clear()
          ..addAll(MoodScale.sleepGenres);
      }
      af.vocal = _vocal;
      af.mood = _mood;
      widget.dj.moodMode = () => AutoFetch.instance.mood;
      af.vocalTerms = [
        if (_vocal != 2)
          for (final v in vibes)
            for (final t in (_vocalTypes[v.label] ?? _vocalDefault))
              if (_typesOn.contains('${v.label}|${t.$1}')) ...t.$2,
        ...MoodScale.words(_energy),
      ];
      widget.dj.vocalMode = () => AutoFetch.instance.vocal;
      widget.dj.pickedGenres = () => AutoFetch.instance.djMode ? const <String>[] : AutoFetch.instance.genres;
      SharedPreferences.getInstance().then((p) {
        p.setInt('simple_vocal', _vocal);
        p.setInt('simple_mood', _mood);
        p.setBool('simple_anystyle', _anyStyle);
        p.setInt('simple_energy', _energy);
        p.setBool('simple_fetch', _fetchOn);
        p.setInt('simple_intensity', _intensity.round());
        p.setInt('simple_scene', _scene);
        p.setInt('simple_decade', _decade);
        p.setBool('simple_bpmany', _bpmAny);
        p.setDouble('simple_bpm_lo', _bpm.start);
        p.setDouble('simple_bpm_hi', _bpm.end);
        p.setStringList('simple_suboff', _subOff.toList());
        p.setStringList('simple_types', _typesOn.toList());
      }).catchError((_) {});
      af.genres = genres;
      af.genre = genres.first;
      af.pinned = true;
      af.mixKinds = false;
      af.intensity = _energy < 0 ? _intensity.round() : MoodScale.intensity(_energy);
      af.scene = _scene;
      af.useYearRange = _decade != 0;
      if (_decade != 0) {
        af.yearFrom = _decade;
        af.yearTo = _decade + 9;
      }
      widget.dj.decadeRange = _decade == 0 ? null : (_decade, _decade + 9);
      af.endless = true;
      af.buffer = 4; // keep fetching until 4 tracks are waiting, so it never runs dry
      var lo = 999.0, hi = 0.0;
      for (final grp in genreGroups) {
        for (final g in grp.$2) {
          if (genres.contains(g.name)) {
            lo = math.min(lo, g.min);
            hi = math.max(hi, g.max);
          }
        }
      }
      if (_useBpm) {
        af.bpmMin = _bpm.start.roundToDouble();
        af.bpmMax = _bpm.end.roundToDouble();
      } else if (_energy >= 0) {
        final w = _anyStyle ? MoodScale.tempo(_energy, 115, 128) : MoodScale.tempo(_energy, hi > 0 ? lo : 0, hi);
        af.bpmMin = w.$1.roundToDouble();
        af.bpmMax = w.$2.roundToDouble();
      } else if (hi > 0) {
        af.bpmMin = lo;
        af.bpmMax = hi;
      }
      await af.save();
      try {
        (await SharedPreferences.getInstance())
            .setStringList('simple_vibes', [for (final i in _picked) '$i']);
      } catch (_) {}
      await _ensureAccount();
      await SlskSetup.setAutoFetchForAutomix(_fetchOn);
      soulseek.manualDisconnect = false;
      await SlskKeeper.instance.setEnabled(true);

      final dj = widget.dj;
      // Only tracks that can really play now: the file is there and it was not
      // played in the last 24 hours (the player skips those).
      final resume = _resume;
      List<String> paths() => [
            ...?resume?.next,
            for (final t in widget.library.tracks)
              if (File(t.path).existsSync() &&
                  !dj.playedRecently(t.path) &&
                  // A chosen DJ: their tracks, not the genre's.
                  (af.djMode ? af.isRequested(t.path) : isPickedGenre(dj.genreOf?.call(t.path) ?? t.genre, genres)))
                t.path,
          ];

      // With a mood set, start with the tracks already at its tempo, if
      // there are enough of them.
      List<String> inMood() {
        final all = paths();
        if (_energy < 0) return all;
        final bpms = {for (final t in widget.library.tracks) t.path: t.bpm};
        final near = [
          for (final p in all)
            if ((bpms[p] ?? 0) <= 1 || (bpms[p]! >= af.bpmMin - 4 && bpms[p]! <= af.bpmMax + 4)) p,
        ];
        return near.length >= _firstTracks ? near : all;
      }

      final req = _hasRequest;
      final reqArtist = _artist.text.trim(), reqTrack = _track.text.trim();
      final hadMusic = paths().length >= _firstTracks;
      if (req && !hadMusic) {
        af.enqueueTracks([Suggestion(reqArtist, reqTrack, 0, 'your request')], widget.library);
      }
      if (!hadMusic && !_fetchOn && paths().isEmpty) {
        setState(() => _note = 'No music on the phone yet. Switch downloads on, or connect your Mac.');
        return;
      }
      if (!hadMusic && _fetchOn && resume == null) {
        // First time: download a few tracks before anything plays.
        final started = DateTime.now();
        var asked = DateTime.fromMillisecondsSinceEpoch(0);
        while (mounted && run == _run && paths().length < _firstTracks) {
          if (DateTime.now().difference(started).inMinutes >= 5) {
            if (paths().isEmpty) {
              setState(() => _note = 'Could not find music. Check your internet and try again.');
              return;
            }
            break; // slow network: start with what has arrived
          }
          if (!soulseek.online) {
            setState(() => _note = 'Connecting…');
          } else {
            setState(() => _note = 'Downloading your first tracks (${paths().length} of $_firstTracks)…${af.status.isNotEmpty ? '\n${af.status}' : ''}');
            final waitingForRequest = req && DateTime.now().difference(started).inSeconds < 90;
            if (!waitingForRequest && !af.running && af.manualPending == 0 && DateTime.now().difference(asked).inSeconds >= 8) {
              asked = DateTime.now();
              final g = genres[math.Random().nextInt(genres.length)];
              dj.onNeedTrack?.call('', 0, null, '', g);
            }
          }
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (!mounted || run != _run) return;
      }
      await MixSettings.instance.load();
      if (resume != null && File(resume.path).existsSync()) {
        dj.automixAllow(resume.path);
        if (await dj.loadFile(0, resume.path)) dj.seekTo(0, resume.resumeAt(dj.deck(0).duration));
      }
      await dj.startAutomix(inMood(),
          fadeSeconds: MixSettings.instance.fade,
          startOffsetSeconds: MixSettings.instance.offset,
          arc: MixSettings.instance.arc,
          lengthMinutes: MixSettings.instance.length,
          style: MixSettings.instance.style);
      MixSettings.instance.apply(dj);
      if (!dj.automixOn) {
        setState(() => _note = dj.automixStatus ?? '');
      } else if (mounted) {
        setState(() => _showChooser = false);
      }
      if (dj.automixOn) {
        unawaited(SetPlaylist.start(
          SetPlaylist.nameFor(_anyStyle ? const ['Any style'] : [for (final v in vibes) v.label],
              bpmLo: _useBpm ? _bpm.start.round() : null,
              bpmHi: _useBpm ? _bpm.end.round() : null,
              decade: _decade,
              at: DateTime.now()),
          () => [
            for (final t in widget.library.tracks)
              // Only the picked genres: better no playlist than a wrong one.
              if (isPickedGenre(dj.genreOf?.call(t.path) ?? t.genre, genres) && dj.automixFits(t.path)) t.path,
          ],
          () => dj.automixOn,
        ));
        unawaited(_suggestForSet(
            SetPlaylist.nameFor(_anyStyle ? const ['Any style'] : [for (final v in vibes) v.label],
                bpmLo: _useBpm ? _bpm.start.round() : null,
                bpmHi: _useBpm ? _bpm.end.round() : null,
                decade: _decade,
                at: DateTime.now()),
            genres,
            _useBpm ? _bpm.start : null,
            _useBpm ? _bpm.end : null));
      }
      if (dj.automixOn && req && hadMusic) {
        dj.armPlayNext();
        af.enqueueTracks([Suggestion(reqArtist, reqTrack, 0, 'your request')], widget.library);
      }
    } catch (e) {
      DebugLog.add('simple', 'start failed: $e');
      if (mounted) setState(() => _note = 'Something went wrong. Try again.');
    } finally {
      if (mounted && run == _run) setState(() => _starting = false);
    }
  }

  void _stop() {
    _run++;
    _showChooser = false;
    widget.dj.stopAutomix();
    setState(() {
      _starting = false;
      _note = '';
    });
  }

  /// The full equaliser (presets, ten sliders, your own saved settings) on its
  /// own screen, turned sideways so the sliders have room.
  Future<void> _openEq() {
    return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _EqPage(dj: widget.dj)));
  }

  /// Artist and title of what is on the deck, cleaned of track numbers and
  /// file endings ("01. Artist - Title.flac" becomes Artist / Title).
  ({String artist, String title}) _cleanNames(DeckState d) => _clean(d.title, d.artist);

  ({String artist, String title}) _clean(String title, String artist) {
    var t = title.replaceFirst(RegExp(r'\.(flac|mp3|m4a|wav|ogg|opus|aiff?)$', caseSensitive: false), '');
    t = t.replaceFirst(RegExp(r'^\d{1,3}\s*[\.\-_)]\s*'), '').trim();
    var a = artist.trim();
    if (a.isEmpty) {
      final dash = t.indexOf(' - ');
      if (dash > 0) {
        a = t.substring(0, dash).trim();
        t = t.substring(dash + 3).trim();
      }
    }
    return (artist: a, title: t);
  }

  /// Copies every favourite (starred tracks and Legends) that is on the phone
  /// to the BeatDeck_Favs folder in Google Drive, unless it is there already.
  /// How much room downloads may take. Lowering what is kept free restarts a
  /// queue that stopped because the phone is nearly full.
  Future<void> _phoneSpace() async {
    await StorageGuard.load();
    final dir = SlskSetup.dirFor(widget.library);
    await StorageGuard.usedBytes(dir);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Widget slider(String title, double value, double max, void Function(double) set) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text('$title: ${value.round()} GB'),
                Slider(
                  value: value.clamp(1, max),
                  min: 1,
                  max: max,
                  divisions: max.round() - 1,
                  label: '${value.round()} GB',
                  onChanged: (v) => setD(() => set(v.roundToDouble())),
                  onChangeEnd: (_) => StorageGuard.save(),
                ),
              ],
            );
        return AlertDialog(
          title: const Text('Phone space'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(StorageGuard.usageLine(dir)),
              slider('Always keep free', StorageGuard.reserveGb, 5, (v) => StorageGuard.reserveGb = v),
              slider('Downloads may use up to', StorageGuard.maxGb, 50, (v) => StorageGuard.maxGb = v),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        );
      }),
    );
    await StorageGuard.save();
  }

  Future<void> _favsToDrive() async {
    await Starred.instance.load();
    await Legends.instance.load();
    bool onPhone(String p) => !MacSync.instance.isStub(p) && File(p).existsSync();
    final paths = <String>{for (final p in Legends.instance.all) if (onPhone(p)) p};
    final found = <String>{};
    for (final t in widget.library.tracks) {
      final n = _clean(t.title, t.artist);
      if (!Starred.instance.has(n.artist, n.title) || !onPhone(t.path)) continue;
      found.add('${n.artist}|${n.title}'.toLowerCase());
      paths.add(t.path);
    }
    final missing = Starred.instance.items.where((s) => !found.contains(s.key)).length;
    final gone = missing == 0 ? '' : ' $missing starred track${missing == 1 ? ' is' : 's are'} not on this phone, so could not be sent.';
    if (!mounted) return;
    if (paths.isEmpty) {
      _toast('No favourite files on this phone to send.$gone');
      return;
    }
    final up = DriveUploader('BeatDeck_Favs');
    final progress = ValueNotifier<String>('Signing in to Google Drive…');
    var open = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Favourites to Drive'),
        content: ValueListenableBuilder<String>(valueListenable: progress, builder: (_, v, __) => Text(v)),
        actions: [
          TextButton(
            onPressed: () {
              up.cancelled = true;
              open = false;
              Navigator.pop(ctx);
            },
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    String result;
    try {
      final r = await up.runFlat(paths.toList(), (done, total, name) {
        if (open) progress.value = '${done + 1} of $total\n$name';
      });
      result = '${r.uploaded} sent to BeatDeck_Favs, ${r.skipped} already there'
          '${r.failed == 0 ? '.' : ', ${r.failed} failed: ${r.lastError}'}';
    } catch (e) {
      result = 'Could not send to Drive: $e';
    }
    if (!mounted) return;
    if (open) {
      open = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
    _toast('$result$gone');
  }

  void _toggleStar(DjController dj) {
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    if (!d.loaded) return;
    final n = _cleanNames(d);
    final genre = d.path == null ? '' : (dj.genreOf?.call(d.path!) ?? '');
    final was = Starred.instance.has(n.artist, n.title);
    Starred.instance.toggle(n.artist, n.title, genre, d.bpm > 1 ? d.bpm.round() : 0);
    _toast(was ? 'Removed from your stars.' : 'Starred: ${n.title}');
  }

  /// Your starred tracks with filters: search, genre, artist and BPM.
  void _showLibrary() {
    final lib = widget.library;
    final dj = widget.dj;
    String q = '', genre = '';
    int decade = 0;
    bool msOnly = false;
    bool macOnly = false;
    int sortMode = 0; // 0 A to Z, 1 BPM low to high, 2 BPM high to low
    RangeValues? bpm;
    Playlist? list;
    var lists = <Playlist>[];
    var wanted = <String, List<(String, String)>>{};
    final listsRead = () async {
      wanted = await SetPlaylist.wanted();
      final saved = await SetPlaylist.saved();
      // Suggestions that have since been downloaded join their playlist.
      for (final p in saved) {
        final left = <(String, String)>[];
        for (final w in wanted[p.id] ?? const <(String, String)>[]) {
          final got = lib.tracks.where((t) => SetPlaylist.isSameTrack(w.$1, w.$2, '${t.artist} ${t.title} ${t.path.split('/').last}'));
          if (got.isEmpty) {
            left.add(w);
          } else if (!p.paths.contains(got.first.path)) {
            p.paths.add(got.first.path);
          }
        }
        if (left.length != (wanted[p.id]?.length ?? 0)) {
          await SetPlaylist.save(p.name, p.paths, id: p.id);
          await SetPlaylist.setWanted(p.id, left);
          wanted[p.id] = left;
        }
      }
      lists = [for (final p in saved.reversed) if (p.paths.isNotEmpty || (wanted[p.id] ?? const []).isNotEmpty) p];
    }();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        builder: (ctx, scroll) => StatefulBuilder(
          builder: (ctx, setS) {
            String gOf(LibraryTrack t) => t.genre.isNotEmpty ? t.genre : (dj.genreOf?.call(t.path) ?? '');
            final all = lib.tracks.toList();
            // One entry per genre, ignoring capital letters (Deep House = Deep house).
            final names = <String, String>{};
            for (final t in all) {
              final g = gOf(t).trim();
              if (g.isNotEmpty) names.putIfAbsent(g.toLowerCase(), () => g);
            }
            final genres = names.keys.toList();
            final bpms = [for (final t in all) if ((t.bpm ?? 0) > 0) t.bpm!];
            final lo = bpms.isEmpty ? 60.0 : bpms.reduce(math.min).floorToDouble();
            final hi = bpms.isEmpty ? 200.0 : math.max(bpms.reduce(math.max).ceilToDouble(), lo + 1);
            final range = bpm == null ? null : RangeValues(bpm!.start.clamp(lo, hi), bpm!.end.clamp(lo, hi));
            bool passes(LibraryTrack t) =>
                (list == null || list!.paths.contains(t.path)) &&
                (!msOnly || AutoFetch.instance.isStyle(t.path)) &&
                (!macOnly || MacSync.instance.isMac(t.path)) &&
                (q.isEmpty || '${t.artist} ${t.title}'.toLowerCase().contains(q.toLowerCase())) &&
                (decade == 0 || (t.year >= decade && t.year <= decade + 9)) &&
                (range == null || ((t.bpm ?? 0) >= range.start && (t.bpm ?? 0) <= range.end));
            // How many tracks each genre has under the other filters; most first, empty ones A to Z.
            final counts = <String, int>{for (final g in genres) g: 0};
            var anyCount = 0;
            for (final t in all) {
              if (!passes(t)) continue;
              anyCount++;
              final g = gOf(t).trim().toLowerCase();
              if (g.isNotEmpty) counts[g] = (counts[g] ?? 0) + 1;
            }
            genres.sort((a, b) {
              final c = counts[b]!.compareTo(counts[a]!);
              return c != 0 ? c : names[a]!.toLowerCase().compareTo(names[b]!.toLowerCase());
            });
            final shown = [
              for (final t in all)
                if (passes(t) && !_pendingDelete.contains(t.path) && (genre.isEmpty || gOf(t).trim().toLowerCase() == genre)) t,
            ]..sort((a, b) {
                if (sortMode == 0 && list != null) {
                  return list!.paths.indexOf(a.path).compareTo(list!.paths.indexOf(b.path));
                }
                if (sortMode != 0) {
                  // Tracks with no tempo go last.
                  final ab = (a.bpm ?? 0) > 0 ? a.bpm! : (sortMode == 1 ? 9999.0 : -1.0);
                  final bb = (b.bpm ?? 0) > 0 ? b.bpm! : (sortMode == 1 ? 9999.0 : -1.0);
                  final c = sortMode == 1 ? ab.compareTo(bb) : bb.compareTo(ab);
                  if (c != 0) return c;
                }
                return '${a.artist} ${a.title}'.toLowerCase().compareTo('${b.artist} ${b.title}'.toLowerCase());
              });
            final playingPath = dj.deck(dj.automixPlayingDeck.clamp(0, 1)).path;
            return ListenableBuilder(listenable: dj, builder: (_, __) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 2, children: [
                  SizedBox(
                    width: double.infinity,
                    child: Row(children: [
                  const Icon(Ph.libraryMusic),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Library (${shown.length}${shown.length == all.length ? '' : ' of ${all.length}'})',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      Text('swipe right to delete · hold to cue next', style: TextStyle(fontSize: 12, color: _dim)),
                    ]),
                  ),
                    ]),
                  ),
                  FutureBuilder<void>(
                    future: listsRead,
                    builder: (_, __) => lists.isEmpty
                        ? const SizedBox.shrink()
                        : SizedBox(
                            width: double.infinity,
                            child: DropdownButton<String>(
                              isExpanded: true,
                              value: list?.id ?? '',
                              items: [
                                const DropdownMenuItem(value: '', child: Text('All tracks')),
                                for (final p in lists)
                                  DropdownMenuItem(value: p.id, child: Text('${p.name} (${p.paths.length}${(wanted[p.id] ?? const []).isEmpty ? '' : ' + ${wanted[p.id]!.length} to get'})', overflow: TextOverflow.ellipsis)),
                              ],
                              onChanged: (v) => setS(() => list = lists.where((p) => p.id == v).firstOrNull),
                            ),
                          ),
                  ),
                  if (list != null)
                    IconButton(
                      tooltip: 'Delete this playlist (the tracks stay)',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final gone = list!;
                        final sure = await showDialog<bool>(
                          context: ctx,
                          builder: (dc) => AlertDialog(
                            title: const Text('Delete this playlist?'),
                            content: Text('${gone.name}\n\nThe tracks stay on your phone.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Keep')),
                              FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Delete')),
                            ],
                          ),
                        );
                        if (sure != true) return;
                        await SetPlaylist.delete(gone.id);
                        lists.removeWhere((p) => p.id == gone.id);
                        if (ctx.mounted) setS(() => list = null);
                      },
                    ),
                  if (list != null && (wanted[list!.id] ?? const []).isNotEmpty)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), visualDensity: VisualDensity.compact),
                      icon: const Icon(Icons.download, size: 18),
                      label: Text('Get ${wanted[list!.id]!.length} suggested'),
                      onPressed: () => _getSuggested(wanted[list!.id]!),
                    ),
                  if (list != null && shown.isNotEmpty)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), visualDensity: VisualDensity.compact),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: const Text('Send to Drive'),
                      onPressed: () => showExportSheet(context, shown, lib: lib, playlistId: list!.id),
                    ),
                  FilterChip(
                    avatar: const Icon(Icons.cloud_outlined, size: 16),
                    label: Text('MAC ${all.where((t) => MacSync.instance.isMac(t.path)).length}'),
                    tooltip: 'Only tracks streamed from your Mac',
                    selected: macOnly,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setS(() => macOnly = v),
                  ),
                  FilterChip(
                    label: Text('MS ${all.where((t) => AutoFetch.instance.isStyle(t.path)).length}'),
                    tooltip: 'Only tracks picked by My style',
                    selected: msOnly,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setS(() => msOnly = v),
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Order the list',
                    icon: Icon(Ph.tune, color: sortMode == 0 ? null : SideDeckTheme.accentA),
                    initialValue: sortMode,
                    onSelected: (v) => setS(() => sortMode = v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 0, child: Text('A to Z (a playlist keeps its order)')),
                      PopupMenuItem(value: 1, child: Text('BPM, slowest first')),
                      PopupMenuItem(value: 2, child: Text('BPM, fastest first')),
                    ],
                  ),
                  if (shown.isNotEmpty)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), visualDensity: VisualDensity.compact),
                      icon: const Icon(Ph.playArrow, size: 18),
                      label: Text(dj.playlistActive ? 'Restart ${shown.length}' : 'Play ${shown.length}'),
                      onPressed: () {
                        final paths = [for (final t in shown) t.path];
                        if (!dj.automixOn) {
                          Navigator.pop(ctx);
                          _playSet(paths);
                          return;
                        }
                        final msg = dj.automixPlaylist(paths);
                        if (msg == null && AutoFetch.instance.running) AutoFetch.instance.stop(); // playlist: no searching
                        if (msg != null) {
                          _toast(msg);
                        } else {
                          _toast('Playing these ${shown.length} in order.');
                          Navigator.pop(ctx);
                        }
                      },
                    ),
                  Builder(builder: (_) {
                    final dups = lib.duplicateTracks().where((t) => Ratings.instance.starsOf(t.path) == 0).toList();
                    if (dups.isEmpty) return const SizedBox.shrink();
                    return TextButton.icon(
                      style: _tight,
                      icon: const Icon(Ph.deleteOutline, size: 16),
                      label: Text('Delete ${dups.length} duplicate${dups.length == 1 ? '' : 's'}'),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: ctx,
                          builder: (dc) => AlertDialog(
                            title: const Text('Delete duplicates?'),
                            content: Text(
                                '${dups.length} extra cop${dups.length == 1 ? 'y' : 'ies'} of tracks you already have will be deleted from the phone. '
                                'The best copy of each (analysed first, then the biggest file) stays. Starred tracks are never deleted.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
                              FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Delete')),
                            ],
                          ),
                        );
                        if (ok == true) {
                          final n = await lib.deleteTracks(dups);
                          _toast('Deleted $n duplicate${n == 1 ? '' : 's'}.');
                          setS(() {});
                        }
                      },
                    );
                  }),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Ph.search), hintText: 'Search artist or track', isDense: true, border: OutlineInputBorder()),
                  onChanged: (v) => setS(() => q = v),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: genres.contains(genre) ? genre : '',
                      dropdownColor: _panel,
                      underline: const SizedBox.shrink(),
                      items: [
                        DropdownMenuItem(value: '', child: Text('Any genre ($anyCount)')),
                        for (final g in genres)
                          DropdownMenuItem(
                            value: g,
                            child: Row(children: [
                              Expanded(child: Text(names[g]!, overflow: TextOverflow.ellipsis)),
                              Text('${counts[g]}',
                                  style: TextStyle(
                                      fontFamily: SideDeckTheme.mono,
                                      color: counts[g] == 0 ? const Color(0xFF6B6860) : SideDeckTheme.accentB)),
                            ]),
                          ),
                      ],
                      onChanged: (v) => setS(() => genre = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (bpms.length > 1)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(color: range == null ? const Color(0xFF2E2E33) : SideDeckTheme.accentA)),
                      onPressed: () async {
                        var tmp = range ?? RangeValues(lo, hi);
                        await showDialog<void>(
                          context: ctx,
                          builder: (dc) => StatefulBuilder(
                            builder: (dc, setD) => AlertDialog(
                              title: Text(tmp.start <= lo && tmp.end >= hi ? 'BPM: any' : 'BPM ${tmp.start.round()} to ${tmp.end.round()}'),
                              content: RangeSlider(
                                values: tmp,
                                min: lo,
                                max: hi,
                                onChanged: (v) {
                                  setD(() => tmp = v);
                                  setS(() => bpm = (v.start <= lo && v.end >= hi) ? null : v);
                                },
                              ),
                              actions: [
                                TextButton(
                                    onPressed: () {
                                      setS(() => bpm = null);
                                      Navigator.pop(dc);
                                    },
                                    child: const Text('Any BPM')),
                                FilledButton(onPressed: () => Navigator.pop(dc), child: const Text('Done')),
                              ],
                            ),
                          ),
                        );
                      },
                      child: Text(range == null ? 'BPM' : '${range.start.round()}-${range.end.round()}',
                          style: TextStyle(color: range == null ? null : SideDeckTheme.accentA)),
                    ),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: decade,
                    dropdownColor: _panel,
                    underline: const SizedBox.shrink(),
                    items: [
                      const DropdownMenuItem(value: 0, child: Text('Any year')),
                      for (final y in const [2020, 2010, 2000, 1990, 1980, 1970, 1960])
                        DropdownMenuItem(value: y, child: Text(y >= 2000 ? 'The ${y}s' : 'The ${y.toString().substring(2)}s')),
                    ],
                    onChanged: (v) => setS(() => decade = v ?? 0),
                  ),
                ]),
              ),
              const Divider(height: 8),
              Expanded(
                child: shown.isEmpty && (list == null || (wanted[list!.id] ?? const []).isEmpty)
                    ? Center(child: Text('No tracks match those filters.', style: TextStyle(color: _dim)))
                    : ListView.builder(
                        controller: scroll,
                        itemCount: shown.length + (list == null ? 0 : (wanted[list!.id] ?? const []).length),
                        itemBuilder: (_, i) {
                          if (i >= shown.length) {
                            final id = list!.id;
                            final w = wanted[id]![i - shown.length];
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.cloud_download_outlined),
                              title: Text('${w.$1} - ${w.$2}', maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text('Suggested, not downloaded yet', style: TextStyle(color: _dim)),
                              onTap: () => _listen(ctx, w.$1, w.$2),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Listen',
                                  icon: const Icon(Icons.headphones, size: 20),
                                  onPressed: () => _listen(ctx, w.$1, w.$2),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Download it',
                                  icon: const Icon(Icons.download, size: 20),
                                  onPressed: () => _getSuggested([w]),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Take out of this playlist',
                                  icon: const Icon(Icons.close, size: 20),
                                  onPressed: () async {
                                    wanted[id] = [...wanted[id]!]..remove(w);
                                    await SetPlaylist.setWanted(id, wanted[id]!);
                                    if (ctx.mounted) setS(() {});
                                  },
                                ),
                              ]),
                            );
                          }
                          final t = shown[i];
                          final sub = [
                            if (t.artist.isNotEmpty) t.artist,
                            if (gOf(t).isNotEmpty) gOf(t),
                            if ((t.bpm ?? 0) > 0) '${t.bpm!.round()} BPM',
                            if (t.year > 0) '${t.year}',
                          ].join('  ·  ');
                          final now = playingPath == t.path;
                          final inList = dj.playlistActive && (dj.playlist?.contains(t.path) ?? false);
                          final tile = ListTile(
                            dense: true,
                            selected: now,
                            selectedColor: SideDeckTheme.accentA,
                            selectedTileColor: const Color(0xFF3A2218),
                            leading: Icon(now ? Ph.equalizer : (MacSync.instance.isStub(t.path) ? Icons.cloud_outlined : (dj.playedRecently(t.path) ? Ph.checkCircleOutline : Ph.playArrow))),
                            trailing: list != null
                                ? Row(mainAxisSize: MainAxisSize.min, children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Suggest another instead',
                                      icon: const Icon(Icons.swap_horiz, size: 20),
                                      onPressed: () => _suggestInstead(ctx, list!, t, () {
                                        if (ctx.mounted) setS(() {});
                                      }),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Take out of this playlist',
                                      icon: const Icon(Icons.close, size: 20),
                                      onPressed: () async {
                                        dj.automixRemove(t.path);
                                        final left = await SetPlaylist.swap(list!.id, t.path);
                                        if (left != null) SetPlaylist.replaceIn(list!.paths, t.path, null);
                                        if (ctx.mounted) setS(() {});
                                      },
                                    ),
                                  ])
                                : (inList && !now ? Text('${dj.playlist!.indexOf(t.path) + 1}', style: TextStyle(fontFamily: SideDeckTheme.mono, color: _dim)) : null),
                            title: Text((AutoFetch.instance.isStyle(t.path) ? 'MS  ' : '') + tidyName(t.title, artist: t.artist), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () {
                              Navigator.pop(ctx);
                              final msg = dj.automixPlayTrack(t.path);
                              if (msg != null) _toast(msg);
                            },
                            // Hold a track: cue it up as the next track, then blend it in.
                            onLongPress: () {
                              HapticFeedback.mediumImpact();
                              if (dj.manualMixStart(prefer: t.path)) {
                                Navigator.pop(ctx);
                                _toast('Cued up next. Move the blend slider to mix it in.');
                              } else {
                                _toast(dj.automixOn ? 'Wait for the current mix to finish.' : 'Start Auto DJ first.');
                              }
                            },
                          );
                          return Dismissible(
                            key: ValueKey('lib-${t.path}'),
                            direction: DismissDirection.startToEnd,
                            background: Container(
                              color: const Color(0xFF8E2F2F),
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.only(left: 20),
                              child: const Icon(Icons.delete_outline, color: Colors.white),
                            ),
                            confirmDismiss: (_) async {
                              if (Ratings.instance.starsOf(t.path) > 0) {
                                _toast('That track is starred. Un-star it first to delete it.');
                                return false;
                              }
                              return true;
                            },
                            onDismissed: (_) {
                              _deleteNow(t.path);
                              _toast('Deleted.');
                              setS(() {});
                            },
                            child: tile,
                          );
                        },
                      ),
              ),
            ]));
          },
        ),
      ),
    );
  }

  /// A playlist track that does not work: offer others like it from the
  /// phone, or download a new one, and put the choice in the same place.
  /// Hear a suggested track straight from a source, without downloading it.
  Future<void> _listen(BuildContext sheet, String artist, String title) async {
    const player = MethodChannel('beatdeck/preview');
    Future<void> stop() => player.invokeMethod<void>('stop').catchError((_) {});
    final source = StreamSource.find(artist, title);
    final links = {
      'YouTube': 'https://www.youtube.com/results?search_query=${Uri.encodeQueryComponent('$artist $title')}',
      'SoundCloud': 'https://soundcloud.com/search?q=${Uri.encodeQueryComponent('$artist $title')}',
      'Bandcamp': 'https://bandcamp.com/search?q=${Uri.encodeQueryComponent('$artist $title')}',
    };
    Future<void> play(String url, int ms) async {
      try {
        await player.invokeMethod<void>('play', {'path': url, 'startMs': 0, 'lenMs': ms});
      } catch (_) {
        _toast('Could not stream it. Try one of the links.');
      }
    }

    await showDialog<void>(
      context: sheet,
      builder: (ctx) => SimpleDialog(
        title: Text('$artist - $title', maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          FutureBuilder<({String? full, String? preview})>(
            future: source,
            builder: (_, got) {
              if (!got.hasData) {
                return const Padding(padding: EdgeInsets.all(16), child: Text('Looking for a stream…'));
              }
              final s = got.data!;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (s.full != null)
                  SimpleDialogOption(onPressed: () => play(s.full!, 20 * 60 * 1000), child: const Text('▶  Play the whole track (Audius)')),
                if (s.preview != null)
                  SimpleDialogOption(onPressed: () => play(s.preview!, 31000), child: const Text('▶  30-second preview (Deezer)')),
                if (s.full != null || s.preview != null) SimpleDialogOption(onPressed: stop, child: const Text('■  Stop'))
                else const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8), child: Text('No direct stream found.')),
              ]);
            },
          ),
          for (final l in links.entries)
            SimpleDialogOption(
              onPressed: () => const MethodChannel('sidedeck/audio').invokeMethod<bool>('openUrl', {'url': l.value}).catchError((_) => false),
              child: Text('Open in ${l.key}'),
            ),
        ],
      ),
    );
    await stop();
  }

  /// Downloads suggested playlist tracks.
  Future<void> _getSuggested(List<(String, String)> tracks) async {
    _toast(tracks.length == 1 ? 'Getting it…' : 'Getting ${tracks.length} tracks…');
    await _ensureAccount();
    soulseek.manualDisconnect = false;
    await SlskKeeper.instance.setEnabled(true);
    AutoFetch.instance.enqueueTracks([for (final t in tracks) Suggestion(t.$1, t.$2, 0, 'your request')], widget.library);
  }

  Future<void> _suggestInstead(BuildContext sheet, Playlist list, LibraryTrack old, VoidCallback changed) async {
    final dj = widget.dj;
    String gOf(LibraryTrack t) => (dj.genreOf?.call(t.path) ?? t.genre).trim().toLowerCase();
    final genre = gOf(old);
    final bpm = old.bpm ?? 0;
    bool like(LibraryTrack t) =>
        t.path != old.path &&
        !list.paths.contains(t.path) &&
        !SetPlaylist.removed.contains(t.path) &&
        !Dislikes.instance.hasTrack(t.artist, t.title) &&
        File(t.path).existsSync() &&
        (genre.isEmpty || isPickedGenre(gOf(t), [genre])) &&
        (bpm <= 0 || ((t.bpm ?? 0) - bpm).abs() <= 5);
    final near = [for (final t in widget.library.tracks) if (like(t)) t]
      ..sort((a, b) {
        final g = (gOf(a) == genre ? 0 : 1).compareTo(gOf(b) == genre ? 0 : 1);
        return g != 0 ? g : ((a.bpm ?? 0) - bpm).abs().compareTo(((b.bpm ?? 0) - bpm).abs());
      });

    Future<void> put(String path) async {
      dj.automixRemove(old.path);
      final now = await SetPlaylist.swap(list.id, old.path, path);
      if (now != null) SetPlaylist.replaceIn(list.paths, old.path, path);
      changed();
    }

    final pick = await showDialog<String>(
      context: sheet,
      builder: (ctx) => SimpleDialog(
        title: Text('Instead of ${old.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          for (final t in near.take(5))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t.path),
              child: Text('${t.artist.isEmpty ? '' : '${t.artist} - '}${tidyName(t.title, artist: t.artist)}  ·  ${(t.bpm ?? 0).round()} BPM',
                  maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Download a new one', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (pick == null) return;
    if (pick.isNotEmpty) {
      await put(pick);
      return;
    }
    final want = genre.isNotEmpty ? genre : genreForBpm(bpm > 0 ? bpm : 124);
    _toast('Looking for another $want track. It takes this place when it arrives.');
    try {
      final found = await SuggestService()
          .underground(want, bpmMin: bpm > 0 ? bpm - 4 : null, bpmMax: bpm > 0 ? bpm + 4 : null, want: 3);
      if (found.isEmpty) {
        _toast('Nothing new found for $want.');
        return;
      }
      final before = {for (final t in widget.library.tracks) t.path};
      await _ensureAccount();
      soulseek.manualDisconnect = false;
      await SlskKeeper.instance.setEnabled(true);
      AutoFetch.instance.enqueueTracks([found.first], widget.library);
      final words = found.first.title.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length > 2);
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(seconds: 5));
        final got = widget.library.tracks.where((t) =>
            !before.contains(t.path) && words.every((w) => '${t.title} ${t.path}'.toLowerCase().contains(w)));
        if (got.isNotEmpty) {
          await put(got.first.path);
          return;
        }
      }
      _toast('The new track has not arrived. Try another.');
    } catch (e) {
      DebugLog.add('simple', 'suggest instead failed: $e');
      _toast('Could not search for another track.');
    }
  }

  void _showStarred() {
    String q = '', genre = '', artist = '';
    RangeValues? bpm;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        builder: (ctx, scroll) => StatefulBuilder(
          builder: (ctx, setS) => ListenableBuilder(
            listenable: Starred.instance,
            builder: (ctx, _) {
              final all = Starred.instance.items;
              final genres = {for (final t in all) if (t.genre.isNotEmpty) t.genre}.toList()..sort();
              final artists = {for (final t in all) if (t.artist.isNotEmpty) t.artist}.toList()..sort();
              final bpms = [for (final t in all) if (t.bpm > 0) t.bpm];
              final lo = bpms.isEmpty ? 60.0 : bpms.reduce(math.min).toDouble();
              final hi = bpms.isEmpty ? 200.0 : math.max(bpms.reduce(math.max).toDouble(), lo + 1);
              final range = bpm == null ? null : RangeValues(bpm!.start.clamp(lo, hi), bpm!.end.clamp(lo, hi));
              final shown = [
                for (final t in all)
                  if ((q.isEmpty || '${t.artist} ${t.title}'.toLowerCase().contains(q.toLowerCase())) &&
                      (genre.isEmpty || t.genre == genre) &&
                      (artist.isEmpty || t.artist == artist) &&
                      (range == null || (t.bpm > 0 && t.bpm >= range.start.round() && t.bpm <= range.end.round())))
                    t,
              ];
              Widget chips(List<String> items, String sel, void Function(String) pick) => SizedBox(
                    height: 40,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      for (final g in items)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(label: Text(g), selected: sel == g, onSelected: (v) => setS(() => pick(v ? g : ''))),
                        ),
                    ]),
                  );
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Row(children: [
                    const Icon(Ph.star, color: Color(0xFFFFC83D)),
                    const SizedBox(width: 8),
                    Text('Starred (${shown.length}${shown.length == all.length ? '' : ' of ${all.length}'})',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Ph.search), hintText: 'Search artist or track', isDense: true, border: OutlineInputBorder()),
                    onChanged: (v) => setS(() => q = v),
                  ),
                ),
                if (genres.isNotEmpty)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: chips(genres, genre, (v) => genre = v)),
                if (artists.length > 1)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 0), child: chips(artists, artist, (v) => artist = v)),
                if (bpms.length > 1)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(children: [
                      Text(range == null ? 'BPM any' : 'BPM ${range.start.round()}-${range.end.round()}',
                          style: TextStyle(color: _dim)),
                      Expanded(
                        child: RangeSlider(
                          values: range ?? RangeValues(lo, hi),
                          min: lo,
                          max: hi,
                          onChanged: (v) => setS(() => bpm = (v.start <= lo && v.end >= hi) ? null : v),
                        ),
                      ),
                    ]),
                  ),
                const Divider(height: 8),
                Expanded(
                  child: shown.isEmpty
                      ? Center(
                          child: Text(all.isEmpty ? 'Tap the star on a track you like.' : 'Nothing matches those filters.',
                              style: TextStyle(color: _dim)))
                      : ListView.builder(
                          controller: scroll,
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final t = shown[i];
                            final sub = [
                              if (t.artist.isNotEmpty) t.artist,
                              if (t.genre.isNotEmpty) t.genre,
                              if (t.bpm > 0) '${t.bpm} BPM',
                            ].join('  ·  ');
                            return ListTile(
                              title: Text(tidyName(t.title, artist: t.artist), maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
                              leading: const Icon(Ph.playArrow),
                              trailing: IconButton(
                                tooltip: 'Remove star',
                                icon: const Icon(Ph.star, color: Color(0xFFFFC83D)),
                                onPressed: () => Starred.instance.toggle(t.artist, t.title, t.genre, t.bpm),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                _playFromList(WishItem(t.artist, t.title));
                              },
                            );
                          },
                        ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  void _cut() {
    if (widget.dj.automixJumpAhead()) return;
    if (!widget.dj.automixCut()) _toast('Near the end and no next track is ready yet. Try Skip in a moment.');
  }

  // Tracks with no genre tag now play like any other, so nothing is flagged.
  bool _unknownKind(DjController dj, String path) => false;

  void _skip() {
    // Next track means a blend: the next one comes in over about 30 s and the
    // BLEND slider follows it (drag it to take over).
    final dj = widget.dj;
    final msg = dj.automixSkip(dj.automixPlayingDeck, blend: 30);
    if (msg != null) _toast(msg);
  }

  void _toast(String m) {
    final h = MediaQuery.of(context).size.height;
    final m2 = ScaffoldMessenger.of(context);
    m2.hideCurrentSnackBar();
    // At the top, under the title, so it never covers the sliders at the bottom.
    m2.showSnackBar(SnackBar(
      content: Text(m),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      margin: EdgeInsets.fromLTRB(16, 0, 16, (h - 170).clamp(0.0, h).toDouble()),
    ));
  }

  /// Token for the automatic log upload, and a send-now button.
  Future<void> _macSheet() async {
    final ms = MacSync.instance;
    await ms.load();
    if (!mounted) return;
    final addr = TextEditingController(text: ms.url);
    final code = TextEditingController(text: ms.pin);
    await showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Connect my Mac'),
        content: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: ms,
            builder: (_, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(
                'On the Mac (same Wi-Fi as this phone):\n'
                '1. Open Terminal and paste:\n'
                'curl -O https://raw.githubusercontent.com/ben-clift/com.benclift.beatdeck.test/main/tools/beatdeck-share.py\n'
                '2. Then run it with your folders, for example:\n'
                'python3 beatdeck-share.py ~/Music ~/Desktop/DJ\n'
                '3. Type the address and code it prints here.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              TextField(controller: addr, decoration: const InputDecoration(labelText: 'Address, e.g. http://192.168.1.20:8765', isDense: true), onChanged: (v) => ms.url = v),
              const SizedBox(height: 6),
              TextField(controller: code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code', isDense: true), onChanged: (v) => ms.pin = v),
              const SizedBox(height: 6),
              Text('Tracks stay on the Mac and stream when they are about to play (keep the Terminal window open). Recent ones stay on the phone up to ${StorageGuard.maxGb.round()} GB, and ${StorageGuard.reserveGb.round()} GB of phone space is always kept free.', style: TextStyle(fontSize: 13, color: _dim)),
              const SizedBox(height: 10),
              if (ms.status.isNotEmpty) Text(ms.status, style: TextStyle(color: SideDeckTheme.accentA)),
              if (ms.running && ms.total > 0) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(value: (ms.done / ms.total).clamp(0.0, 1.0)),
                Text('${ms.done} of ${ms.total} · 10 at a time', style: TextStyle(fontSize: 13, color: _dim)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => ms.running ? ms.stop() : ms.test(), child: ListenableBuilder(listenable: ms, builder: (_, __) => Text(ms.running ? 'Stop' : 'Test'))),
          ListenableBuilder(
            listenable: ms,
            builder: (_, __) => FilledButton(
              onPressed: ms.running
                  ? null
                  : () {
                      ms.url = addr.text;
                      ms.pin = code.text;
                      unawaited(ms.start(widget.library));
                    },
              child: Text(ms.running ? 'Syncing…' : 'Bring my tracks over'),
            ),
          ),
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _logSettings() async {
    await LogUpload.load();
    if (!mounted) return;
    final c = TextEditingController(text: LogUpload.token);
    await showDialog<void>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setD) => AlertDialog(
          title: const Text('Send logs automatically'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Every 15 minutes of play, and after a failure, the log is sent so problems can be fixed without copying and pasting.'),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'GitHub token', isDense: true),
              onChanged: (v) {
                LogUpload.token = v;
                LogUpload.save();
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Send automatically'),
              subtitle: Text(LogUpload.status.isEmpty ? (LogUpload.token.trim().isEmpty ? 'Off until a token is set' : 'On') : LogUpload.status),
              value: LogUpload.auto,
              onChanged: (v) {
                setD(() => LogUpload.auto = v);
                LogUpload.save();
              },
            ),
          ]),
          actions: [
            TextButton(
              onPressed: () async {
                await LogUpload.send(reason: 'manual');
                setD(() {});
              },
              child: const Text('Send now'),
            ),
            FilledButton(onPressed: () => Navigator.pop(dc), child: const Text('Done')),
          ],
        ),
      ),
    );
  }

  /// One line per track in the library with the tempo and key found, so odd
  /// readings (a drum and bass track at half speed, say) are easy to spot.
  /// Every track's tempo, key, genre and length. One with no length or tempo
  /// also says why, and those reasons are counted at the top.
  Future<void> _copyTempoReport() async {
    const keys = ['C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'];
    String key(int? k) => k == null || k < 0 || k > 23 ? '-' : '${keys[k % 12]}${k >= 12 ? 'm' : ''}';
    _toast('Checking your tracks…');
    final rows = <String>[];
    final why = <String, int>{};
    for (final t in [...widget.library.tracks]) {
      var row =
          '${t.artist.isEmpty ? '' : '${t.artist} - '}${t.title} | ${t.bpm == null ? '-' : t.bpm!.toStringAsFixed(1)} BPM | ${key(t.key)} | ${t.genre.isEmpty ? '-' : t.genre} | ${(t.durationMs / 1000).round()}s';
      if (t.durationMs <= 0 || t.bpm == null) {
        final problem = await openProblem(t.path);
        why[problem] = (why[problem] ?? 0) + 1;
        row += ' | ${t.path.split('.').last.toLowerCase()} | WHY: $problem';
      }
      rows.add(row);
    }
    final summary = [for (final e in why.entries) '${e.value} x ${e.key}'];
    await Clipboard.setData(ClipboardData(text: ['Tempo report (${rows.length} tracks)', ...summary, ...rows].join('\n')));
    if (mounted) _toast('Copied the tempo report for ${rows.length} tracks. Paste it into a message.');
  }

  void _copyLog() {
    Clipboard.setData(ClipboardData(text: DebugLog.instance.lines.join("\n")));
    DebugLog.instance.markCopied();
    _toast('Copied. Paste it into a message to Ben.');
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) => PopupMenuItem(
        value: value,
        child: Row(children: [
          Icon(icon, size: 20, color: SideDeckTheme.accentA),
          const SizedBox(width: 12),
          Text(label),
          if (value.startsWith('m:')) ...[const Spacer(), const Icon(Icons.chevron_right, size: 20)],
        ]),
      );

  /// The second level of the ⋮ menu.
  Future<void> _subMenu(String group) async {
    final rows = <(String, String)>[
      if (group == 'find') ...[
        ('explore', 'Explore new artists, labels and tracks'),
        ('remixes', 'Find remixes'),
        ('shazam', 'Shazam a song'),
      ],
      if (group == 'storage') ...[
        ('upload', 'Upload music to Google Drive'),
        ('favs', 'Send favourites to Google Drive'),
        ('cleanup', 'Free up space'),
        ('space', 'Phone space for downloads'),
        ('mac', 'Connect my Mac (shared folders)'),
      ],
      if (group == 'help') ...[
        ('log', 'Report a problem (copy log)'),
        ('send', 'Send logs to Ben automatically'),
        ('prepare', 'Prepare tracks for mixing'),
        ('tempo', 'Copy tempo report of my tracks'),
        if (!AppMode.fixed) ('pro', 'Switch to Pro mode'),
        ('admin', Admin.on.value ? 'Admin: turn off' : 'Admin code'),
      ],
    ];
    final title = const {'find': 'Find music', 'storage': 'Storage & Drive', 'help': 'Help & settings'}[group]!;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ),
            for (final (id, label) in rows) ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, id)),
          ]),
        ),
      ),
    );
    if (picked != null && mounted) _onMenu(picked);
  }

  void _onMenu(String v) {
    if (v.startsWith('m:')) _subMenu(v.substring(2));
    if (v == 'library') _showLibrary();
    if (v == 'discogs') {
      askDiscogsToken(context).then((saved) {
        if (!saved || !mounted) return;
        setState(() => _mapTurn++); // the map picks it up
        _toast('Discogs added.');
      });
    }
    if (v == 'upload') _uploadDownloads();
    if (v == 'prepare') _prepareTracks();
    if (v == 'cleanup') Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StorageCleanupPage(library: widget.library)));
    if (v == 'remixes') Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RemixFinderPage(library: widget.library)));
    if (v == 'shazam') _shazam();
    if (v == 'log') _copyLog();
    if (v == 'tempo') _copyTempoReport();
    if (v == 'send') _logSettings();
    if (v == 'mac') _macSheet();
    if (v == 'explore') Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ExplorePage(host: fullAppFinderHost(widget.library))));
    if (v == 'projector') _openProjector();
    if (v == 'look') Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AppearancePage()));
    if (v == 'pro') AppMode.set(false);
    if (v == 'favs') _favsToDrive();
    if (v == 'space') _phoneSpace();
    if (v == 'admin') showAdminDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    final dj = widget.dj;
    return ListenableBuilder(
      listenable: Listenable.merge([dj, AutoFetch.instance, soulseek]),
      builder: (context, _) {
        final on = dj.automixOn;
        WidgetsBinding.instance.addPostFrameCallback((_) => _npUpdate(dj));
        final viz = on && !_showChooser && _introDone && !_welcome;
        if (dj.spectrumOn != viz) {
          WidgetsBinding.instance.addPostFrameCallback((_) => dj.setSpectrumOn(viz));
        }
        return Scaffold(
          backgroundColor: _bg,
          body: SafeArea(
            child: Padding(
              padding: (viz && MediaQuery.of(context).orientation == Orientation.landscape)
                  ? const EdgeInsets.all(6)
                  : const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!(viz && MediaQuery.of(context).orientation == Orientation.landscape) && !(_welcome && _introDone)) Row(children: [
                    if (on && !_showChooser && !_welcome)
                      IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Ph.keyboardArrowDown, size: 30),
                        onPressed: () => setState(() => _showChooser = true),
                      ),
                    Text(on && !_showChooser && !_welcome ? 'The Booth' : 'BeatDeck',
                        style: const TextStyle(fontFamily: SideDeckTheme.label, fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 2.2)),
                    const Spacer(),
                    ValueListenableBuilder<bool>(
                      valueListenable: Admin.on,
                      builder: (context, isAdmin, _) => isAdmin
                          ? TextButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => AdminHubPage(dj: widget.dj, library: widget.library))),
                              icon: const Icon(Icons.apps),
                              label: const Text('Apps'),
                            )
                          : const SizedBox.shrink(),
                    ),
                    IconButton(
                      tooltip: 'Screen brightness',
                      icon: const Icon(Ph.brightness6),
                      onPressed: () => ScreenBrightness.set((ScreenBrightness.level + 1) % 4),
                    ),
                    PopupMenuButton<String>(
                      onSelected: _onMenu,
                      itemBuilder: (_) => [
                        if (Expiry.expiresAt != null)
                          PopupMenuItem(
                            enabled: false,
                            child: FutureBuilder<String?>(
                              future: Expiry.remaining(),
                              builder: (_, snap) => Text('Test version: ${snap.data ?? '…'}'),
                            ),
                          ),
                        _menuItem('library', Ph.libraryMusic, 'Library & playlists'),
                        _menuItem('m:find', Ph.search, 'Find music'),
                        _menuItem('look', Ph.brightness6, 'Appearance'),
                        _menuItem('projector', Icons.cast, 'Projector'),
                        _menuItem('m:storage', Ph.cloudUploadOutlined, 'Storage & Drive'),
                        _menuItem('discogs', Icons.vpn_key_outlined, 'Add Discogs token'),
                        _menuItem('m:help', Icons.help_outline, 'Help & settings'),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Expanded(child: !_introLoaded ? const SizedBox.shrink() : (!_introDone ? _intro() : (_welcome ? EnterView(onEnter: () => setState(() => _welcome = false)) : (on && !_showChooser ? _playing(dj) : _chooser())))),
                  if (viz && MediaQuery.of(context).orientation == Orientation.portrait) _bottomBar(dj),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Small "now playing" bar on the genre screen: tap it to go back.
  /// Tell it what you think of the track playing.
  Widget _feedbackRow(DjController dj) {
    final deck = dj.automixPlayingDeck.clamp(0, 1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        // Just the signs; holding one says what it does.
        for (final (icon, tip, act) in [
          (Icons.remove, 'Less like this', () => _toast(dj.automixLessLike(deck))),
          (Icons.add, 'More like this', () => _toast(dj.automixMoreLike(deck))),
        ]) ...[
          if (icon == Icons.add) const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: tip,
              child: OutlinedButton(onPressed: act, child: Icon(icon, size: 28, semanticLabel: tip)),
            ),
          ),
        ],
      ]),
      if (dj.moreLikeStatus != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(dj.moreLikeStatus!, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _dim)),
        ),
    ]);
  }

  Widget _miniPlayer(DjController dj) {
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    return Material(
      color: _panel,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: () => setState(() => _showChooser = false),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Row(children: [
            Icon(Ph.equalizer, color: _green),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('NOW PLAYING', style: TextStyle(fontSize: 11.5, letterSpacing: 1.2, color: _dim)),
                Text(d.loaded ? tidyName(d.title, artist: d.artist) : '…', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
            IconButton(
              tooltip: dj.automixPaused ? 'Play' : 'Pause',
              icon: Icon(dj.automixPaused ? Ph.playArrow : Ph.pause),
              onPressed: dj.automixPauseToggle,
            ),
            FilledButton(onPressed: () => setState(() => _showChooser = false), child: const Text('Booth')),
          ]),
        ),
      ),
    );
  }

  Widget _sectionLink({required IconData icon, required String title, required String summary, required bool open, required VoidCallback onTap, bool opens = true}) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: ThemeSettings.instance.box(size: 50),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: SideDeckTheme.accentA.withValues(alpha: .16), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 22, color: SideDeckTheme.accentA),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _dim)),
            ]),
          ),
          Icon(!opens ? Icons.chevron_right : (open ? Ph.keyboardArrowUp : Ph.keyboardArrowDown), color: SideDeckTheme.accentB),
        ]),
      ),
    );
  }

  String _optionsSummary() {
    final b = <String>[];
    b.add(const ['Happy or sad', 'Sad', 'Moody', 'Bright', 'Happy'][_mood]);
    if (_vocal != 0) b.add(_vocal == 1 ? 'Vocal' : 'Instrumental');
    if (_useBpm) b.add('${_bpm.start.round()}-${_bpm.end.round()} BPM');
    if (_decade != 0) b.add('${_decade}s');
    if (_energy < 0 && _intensity.round() > 0) b.add(const ['', 'Medium', 'High', 'Peak'][_intensity.round()]);
    if (_scene != 0) b.add(_scene == 1 ? 'Mainstream' : 'Underground');
    if (!_fetchOn) b.add('No downloads');
    return b.join(' · ');
  }

  /// Sleep to epic, 0 to 100.
  Widget _energyBox() {
    final any = _energy < 0;
    final at = any ? 50 : _energy;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      decoration: ThemeSettings.instance.box(size: 50),
      child: Column(children: [
        Row(children: [
          const Text('Mood', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(any ? 'Any' : '${MoodScale.name(at)} · $at',
              style: TextStyle(fontSize: 16, color: SideDeckTheme.accentA, fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('Any'), selected: any, onSelected: _starting ? null : (v) => setState(() => _energy = v ? -1 : 50)),
        ]),
        Opacity(
          opacity: any ? .45 : 1,
          child: Slider(
            value: at.toDouble(),
            min: 0,
            max: 100,
            divisions: 100,
            label: '${MoodScale.name(at)} $at',
            onChanged: _starting ? null : (v) => setState(() => _energy = v.round()),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (final end in const ['SLEEP 0', '100 EPIC'])
            Text(end, style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 13, color: _dim)),
        ]),
        // Say plainly which of the two is setting the speed.
        if (!any && !_bpmAny)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            decoration: BoxDecoration(
              color: SideDeckTheme.accentB.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: SideDeckTheme.accentB),
            ),
            child: Row(children: [
              Expanded(
                child: Text('The mood is setting the speed. Your BPM ${_bpm.start.round()} to ${_bpm.end.round()} is not used.',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              TextButton(onPressed: _starting ? null : () => setState(() => _energy = -1), child: const Text('Use BPM')),
            ]),
          ),
        if (MoodScale.asleep(_energy))
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('Plays ambient and chill instead of your genres.', style: TextStyle(fontSize: 13, color: _dim))),
      ]),
    );
  }

  /// Happy to sad meter. The track's musical key decides: minor keys sound sad, major keys happy.
  Widget _moodBox() {
    const names = ['Whatever', 'Sad', 'Moody', 'Bright', 'Happy'];
    final any = _mood == 0;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Happy or sad', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(names[_mood], style: TextStyle(color: SideDeckTheme.accentA, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Whatever'),
            selected: any,
            onSelected: _starting ? null : (v) => setState(() => _mood = v ? 0 : 3),
          ),
        ]),
        Opacity(
          opacity: any ? .35 : 1,
          child: Row(children: [
            Text('SAD', style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: _dim)),
            Expanded(
              child: Slider(
                value: any ? 2.5 : _mood.toDouble(),
                min: 1,
                max: 4,
                divisions: 3,
                onChanged: _starting ? null : (v) => setState(() => _mood = v.round()),
              ),
            ),
            Text('HAPPY', style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: _dim)),
          ]),
        ),
        const Text('Chosen by each track\'s musical key: minor sounds sad, major sounds happy.',
            style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      ]),
    );
  }

  void _openProjector() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProjectorPage(dj: widget.dj)));
  }

  String _mapCentre = ''; // where the front page's map was left
  final _sheetSize = ValueNotifier<double>(_sheetStart);
  static const _sheetStart = 0.30;
  int _mapTurn = 0; // bumped to redraw the front map where full screen left it

  /// The front page: the artist map, with everything else in a list that pulls
  /// up over it. Start stays put underneath.
  Widget _chooser() {
    final map = ArtistMapPage(
      key: ValueKey('front-map-$_mapTurn'),
      embedded: true,
      start: _mapCentre.isNotEmpty ? _mapCentre : _djName.text.trim(),
      year: _djYear,
      library: widget.library,
      genres: [for (final i in _vibeOrder) (_vibes[i].label, _vibes[i].genres)],
      genre: _picked.isEmpty ? '' : _vibes[_picked.first].label,
      onChosen: _playLike,
      onCentre: (name) => _mapCentre = name,
      onExpand: (name) => _artistMap(at: name),
      onGenre: _chooseGenre,
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          return Stack(children: [
            // The map grows as the list is pulled down. It is never squashed
            // smaller than this: the list and keyboard just cover it.
            ValueListenableBuilder<double>(
              valueListenable: _sheetSize,
              child: map,
              builder: (_, size, child) {
                final high = math.max(box.maxHeight * (1 - math.min(size, _sheetStart)), 390.0);
                return Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: math.min(high, box.maxHeight),
                  child: ClipRect(child: OverflowBox(alignment: Alignment.topCenter, minHeight: high, maxHeight: high, child: child)),
                );
              },
            ),
            NotificationListener<DraggableScrollableNotification>(
              onNotification: (n) {
                _sheetSize.value = n.extent;
                return false;
              },
              child: DraggableScrollableSheet(
                initialChildSize: _sheetStart,
                minChildSize: 0.11,
                maxChildSize: 1,
                snap: true,
                snapSizes: const [_sheetStart],
                builder: (context, scroll) => Container(
                  decoration: BoxDecoration(
                    color: _panel,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                    border: Border.all(color: SideDeckTheme.accentA.withValues(alpha: .35)),
                    boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, -4))],
                  ),
                  child: _choices(scroll),
                ),
              ),
            ),
          ]);
        }),
      ),
      // Pinned, so the way into the booth is always on screen while music plays.
      if (widget.dj.automixOn) ...[
        const SizedBox(height: 8),
        _miniPlayer(widget.dj),
        const SizedBox(height: 6),
        _feedbackRow(widget.dj),
      ],
      const SizedBox(height: 10),
      SizedBox(
        height: 60,
        child: FilledButton.icon(
          onPressed: _starting ? null : _start,
          icon: const Icon(Ph.playArrow, size: 30),
          label: Text(_starting ? 'Starting…' : (widget.dj.automixOn ? 'Restart with these' : 'Start'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        ),
      ),
      if (_note.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(_note, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFB8B3AA))),
      ],
      if (_starting) TextButton(onPressed: _stop, child: const Text('Cancel')),
    ]);
  }

  /// A heading over each group of rows in the list.
  Widget _group(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(title,
            style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 14, letterSpacing: 2, color: SideDeckTheme.accentA)),
      );

  Widget _choices(ScrollController scroll) {
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      children: [
        Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(3)))),
        const SizedBox(height: 10),
        const Text('What do you feel like?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        _energyBox(),
        const SizedBox(height: 10),
        _pickUpButton(),
        ListenableBuilder(
          listenable: AutoFetch.instance,
          builder: (_, __) => !AutoFetch.instance.djMode
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    avatar: const Icon(Ph.equalizer, size: 16),
                    label: Text('Playing ${AutoFetch.instance.djName}’s kind of tracks'),
                    onDeleted: AutoFetch.instance.leaveDj,
                    deleteButtonTooltipMessage: 'Go back to genres',
                  ),
                ),
        ),
        _group('PLAY'),
        if (_bpmClash().isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: SideDeckTheme.accentB.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: SideDeckTheme.accentB),
            ),
            child: Row(children: [
              Expanded(
                child: Text('No ${_bpmClash().join(' or ')} at ${_bpm.start.round()} to ${_bpm.end.round()} BPM.',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              TextButton(onPressed: _starting ? null : () => setState(() => _bpmAny = true), child: const Text('Any BPM')),
            ]),
          ),
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: ThemeSettings.instance.box(size: 50),
          child: Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: const Text('Any style that fits', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              subtitle: Text('The mood and tempo choose the music', style: TextStyle(fontSize: 13, color: _dim)),
              value: _anyStyle,
              onChanged: _starting ? null : (v) => setState(() => _anyStyle = v),
            ),
          ),
        ),
        _sectionLink(
          icon: Ph.equalizer,
          title: 'Genres',
          summary: _anyStyle
              ? 'Any style is on, so these are not used'
              : _picked.isEmpty
              ? 'None picked'
              : (_picked.length <= 2
                  ? _picked.map((i) => _vibes[i].label).join(', ')
                  : '${_vibes[_picked.first].label} +${_picked.length - 1}'),
          open: _genresOpen,
          onTap: () => setState(() => _genresOpen = !_genresOpen),
        ),
        if (_genresOpen) Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final i in _vibeOrder)
              FilterChip(
                label: Text(_vibes[i].label, style: const TextStyle(fontSize: 16)),
                selected: _picked.contains(i),
                onSelected: _starting ? null : (_) => _toggle(i),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              ),
          ],
        )),
        const SizedBox(height: 6),
        _sectionLink(
          icon: Ph.tune,
          title: 'Options',
          summary: _optionsSummary(),
          open: _optionsOpen,
          onTap: () => setState(() => _optionsOpen = !_optionsOpen),
        ),
        if (_optionsOpen) ...[
          _moodBox(),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: Text('Sub-genres', style: TextStyle(fontSize: 14, color: SideDeckTheme.accentB)),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final i in _picked)
          if (_vibes[i].genres.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${_vibes[i].label}:', style: const TextStyle(color: Color(0xFFB8B3AA))),
                for (final g in _vibes[i].genres)
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(g),
                    selected: !_subOff.contains(g),
                    onSelected: _starting
                        ? null
                        : (v) {
                            setState(() => v ? _subOff.remove(g) : _subOff.add(g));
                            _savePicks();
                          },
                  ),
              ]),
            ),
              if (!_picked.any((i) => _vibes[i].genres.length > 1))
                const Text('Nothing more to choose for this genre.', style: TextStyle(color: Color(0xFFB4B0A8))),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Vocals', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Spacer(),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Any')),
              ButtonSegment(value: 1, label: Text('Vocal')),
              ButtonSegment(value: 2, label: Text('Instrumental')),
            ],
            selected: {_vocal},
            onSelectionChanged: _starting ? null : (v) => setState(() => _vocal = v.first),
          ),
        ]),
        if (_vocal != 2)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text('Vocal styles', style: TextStyle(fontSize: 14, color: SideDeckTheme.accentB)),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final i in _picked)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${_vibes[i].label} vocals:', style: const TextStyle(color: Color(0xFFB8B3AA))),
                for (final t in (_vocalTypes[_vibes[i].label] ?? _vocalDefault))
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(t.$1),
                    selected: _typesOn.contains('${_vibes[i].label}|${t.$1}'),
                    onSelected: _starting
                        ? null
                        : (v) => setState(() => v ? _typesOn.add('${_vibes[i].label}|${t.$1}') : _typesOn.remove('${_vibes[i].label}|${t.$1}')),
                  ),
              ]),
            ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        Row(children: [
          const Text('Speed (BPM)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(_bpmAny ? 'Any' : '${_bpm.start.round()} to ${_bpm.end.round()}',
              style: TextStyle(color: SideDeckTheme.accentA, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Switch(
            value: !_bpmAny,
            onChanged: _starting ? null : (v) => setState(() => _bpmAny = !v),
          ),
        ]),
        if (!_bpmAny)
          RangeSlider(
            values: _bpm,
            min: 70,
            max: 180,
            divisions: 110,
            labels: RangeLabels('${_bpm.start.round()}', '${_bpm.end.round()}'),
            onChanged: _starting ? null : (v) => setState(() => _bpm = v),
          ),
        const SizedBox(height: 12),
        Row(children: [
          const Text('Intensity', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(const ['Any', 'Medium', 'High', 'Peak'][_intensity.round()],
              style: TextStyle(color: SideDeckTheme.accentA, fontWeight: FontWeight.w700)),
        ]),
        Slider(
          value: _intensity,
          min: 0,
          max: 3,
          divisions: 3,
          label: const ['Any', 'Medium', 'High', 'Peak'][_intensity.round()],
          onChanged: _starting ? null : (v) => setState(() => _intensity = v),
        ),
        const SizedBox(height: 4),
        Row(children: [
          const Text('Scene', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Spacer(),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Any')),
              ButtonSegment(value: 1, label: Text('Mainstream')),
              ButtonSegment(value: 2, label: Text('Underground')),
            ],
            selected: {_scene},
            onSelectionChanged: _starting ? null : (v) => setState(() => _scene = v.first),
          ),
        ]),
        const Text('Mainstream: Traxsource and NME picks. Underground: Hardwax, Resident Advisor, Bandcamp and Discogs.',
            style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Download new tracks', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          subtitle: const Text('Off: only your own music and Mac tracks play', style: TextStyle(fontSize: 13)),
          value: _fetchOn,
          onChanged: _starting ? null : (v) => setState(() => _fetchOn = v),
        ),
        Row(children: [
          const Text('Year', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Spacer(),
          DropdownButton<int>(
            value: _decade,
            underline: const SizedBox.shrink(),
            dropdownColor: _panel,
            items: [
              const DropdownMenuItem(value: 0, child: Text('Any year')),
              for (final y in const [2020, 2010, 2000, 1990, 1980, 1970, 1960])
                DropdownMenuItem(value: y, child: Text(y >= 2000 ? 'The ${y}s' : "The ${y.toString().substring(2)}s")),
            ],
            onChanged: _starting ? null : (v) => setState(() => _decade = v ?? 0),
          ),
        ]),
        ],
        _group('FIND MUSIC'),
        _sectionLink(
          icon: Icons.album_outlined,
          title: 'Pick a DJ',
          summary: 'Every genre and sub-genre',
          opens: false,
          open: false,
          onTap: _pickDj,
        ),
        const SizedBox(height: 6),
        _sectionLink(
          icon: Icons.music_video_outlined,
          title: 'TikTok',
          summary: 'Find tunes from posts',
          open: _tiktokOpen,
          onTap: () => setState(() => _tiktokOpen = !_tiktokOpen),
        ),
        if (_tiktokOpen) ...[
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: _openTikTok, icon: const Icon(Icons.open_in_new, size: 18), label: const Text('Browse posts on TikTok')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _pasteTikTok, icon: const Icon(Icons.paste, size: 18), label: const Text('Find the tune from a copied link')),
        ],
        const SizedBox(height: 6),
        _sectionLink(
          icon: Icons.auto_awesome,
          title: 'Make a set',
          summary: '"1hr Burning Man set"',
          open: _makeOpen,
          onTap: () => setState(() => _makeOpen = !_makeOpen),
        ),
        if (_makeOpen) ...[
          const SizedBox(height: 10),
          _makeSetBox(),
        ],
        const SizedBox(height: 6),
        _sectionLink(
          icon: Ph.search,
          title: 'DJ',
          summary: 'Tracks a DJ would play',
          open: _djOpen,
          onTap: () => setState(() => _djOpen = !_djOpen),
        ),
        if (_djOpen) ...[
          const SizedBox(height: 10),
          _djBox(),
        ],
        const SizedBox(height: 6),
        _sectionLink(
          icon: Icons.local_offer_outlined,
          title: 'Record label',
          summary: 'Its artists and tracks',
          open: _labelOpen,
          onTap: () => setState(() => _labelOpen = !_labelOpen),
        ),
        if (_labelOpen) ...[
          const SizedBox(height: 10),
          _labelBox(),
        ],
        _group('YOUR MUSIC'),
        _sectionLink(
          icon: Ph.libraryMusic,
          title: 'Library & playlists',
          summary: 'Your tracks and saved sets',
          open: false,
          opens: false,
          onTap: _showLibrary,
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  String _mmss(double sec) {
    final t = sec.isFinite && sec > 0 ? sec.round() : 0;
    return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
  }

  ({String title, String artist}) _nameOf(String path) {
    for (final t in widget.library.tracks) {
      if (t.path == path) return (title: t.title, artist: t.artist);
    }
    final f = path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    return (title: f, artist: '');
  }

  Future<void> _sheet(String title, Widget body) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            body,
          ]),
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap, {bool sel = false, String? sub}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Container(
          decoration: ThemeSettings.instance.box(
              color: sel ? Color.lerp(SideDeckTheme.panelAlt, SideDeckTheme.accentA, 0.22) : SideDeckTheme.panelAlt, hot: sel, size: 60),
          child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: ThemeSettings.instance.shapeBorder(size: 60),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 24, color: sel ? SideDeckTheme.accentA : null),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label.toUpperCase(), maxLines: 1,
                      style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: .6,
                          color: sel ? SideDeckTheme.accentA : null)),
                ),
                if (sub != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(sub, maxLines: 1,
                        style: TextStyle(fontFamily: SideDeckTheme.mono, fontSize: 12, color: SideDeckTheme.accentB)),
                  ),
              ]),
            ),
          ),
        )),
      ),
    );
  }

  static final _tight = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    minimumSize: const Size(0, 36),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: const TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 14, letterSpacing: .4),
  );

  /// Pitch (tempo) fader and volume, pinned to the bottom of the Booth.
  Widget _bottomBar(DjController dj) {
    final di = dj.automixPlayingDeck.clamp(0, 1);
    final d = dj.deck(di);
    final pct = (d.rate - 1) * 100;
    final bpm = d.bpm > 1 ? (d.bpm * d.rate).toStringAsFixed(1) : '--';
    Widget lab(String t, String v) => SizedBox(
          width: 96,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(t, style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 1.2, color: _dim)),
            Text(v, style: const TextStyle(fontFamily: SideDeckTheme.mono, fontSize: 13)),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: ThemeSettings.instance.box(size: 120),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const SizedBox(width: 44),
          GestureDetector(onDoubleTap: () => dj.setRate(di, 1.0), child: lab('PITCH', '$bpm BPM')),
          Expanded(
            child: Slider(
              min: -10,
              max: 10,
              value: pct.clamp(-10.0, 10.0),
              onChanged: d.loaded ? (v) => dj.setRate(di, 1 + v / 100) : null,
            ),
          ),
          SizedBox(
            width: 48,
            child: GestureDetector(
              onTap: () => dj.setRate(di, 1.0),
              child: Text('${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%',
                  textAlign: TextAlign.right, style: TextStyle(fontFamily: SideDeckTheme.mono, fontSize: 13, color: _dim)),
            ),
          ),
        ]),
        Row(children: [
          // Holds the blend where it is; only live while two tracks are mixing.
          SizedBox(
            width: 44,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Opacity(
                opacity: dj.blending ? 1 : 0.35,
                child: _orb(dj.blendHeld ? Ph.playArrow : Ph.pause, dj.toggleBlendHold,
                    tip: dj.blendHeld ? 'Let the blend finish' : 'Hold the blend here', size: 36, sel: dj.blendHeld),
              ),
            ),
          ),
          lab('BLEND', dj.blending ? '${(dj.blendProgress * 100).round()}%${dj.blendHeld ? ' held' : ''}' : (dj.manualPending ? 'starting…' : 'manual')),
          Expanded(
            child: Slider(
              min: 0,
              max: 1,
              value: dj.blending ? dj.blendProgress.clamp(0.0, 1.0) : 0.0,
              onChanged: (v) {
                if (dj.blending) {
                  dj.takeBlend(v); // drag it any time: you take over from where it is
                } else if (v > 0.02 && !dj.manualPending) {
                  if (!dj.manualMixStart()) _toast(dj.automixOn ? 'Still finding the next track…' : 'Start Auto DJ first.');
                }
              },
            ),
          ),
          const SizedBox(width: 48),
        ]),
        Row(children: [
          const SizedBox(width: 44),
          lab('VOLUME', '${(dj.master * 100).round()}%'),
          Expanded(
            child: Slider(min: 0, max: 1, value: dj.master.clamp(0.0, 1.0), onChanged: dj.setMaster),
          ),
          const SizedBox(width: 48),
        ]),
      ]),
    );
  }

  /// Small label on queue rows picked by My style.
  Widget _styleTag() => Container(
        margin: const EdgeInsets.only(top: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(border: Border.all(color: SideDeckTheme.accentA), borderRadius: BorderRadius.circular(3)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Ph.insights, size: 12, color: SideDeckTheme.accentA),
          SizedBox(width: 4),
          Text('MY STYLE',
              style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 1, color: SideDeckTheme.accentA)),
        ]),
      );

  /// Which list suggested a track: Mac, Traxsource, Hardwax, RA, NME, Bandcamp,
  /// Discogs, My style or Soulseek. Nothing for a plain library track.
  Widget _srcTag(String? path) {
    final label = (path == null || path.isEmpty) ? '' : AutoFetch.instance.sourceLabel(path);
    if (label.isEmpty) return const SizedBox.shrink(); // plain library tracks show nothing
    final text = label;
    return Container(
      margin: const EdgeInsets.only(top: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: const Color(0x22FFFFFF), borderRadius: BorderRadius.circular(3)),
      child: Text('FOUND ON ${text.toUpperCase()}',
          style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1, color: _dim)),
    );
  }

  Widget _queueCard(DjController dj, DeckState d, List<String> upcoming, String status) {
    return
Container(
          padding: const EdgeInsets.all(14),
          decoration: ThemeSettings.instance.box(size: 300),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('Queue', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const Spacer(),
              TextButton.icon(
                style: _tight,
                onPressed: _showLibrary,
                icon: const Icon(Ph.libraryMusic, size: 16),
                label: ListenableBuilder(listenable: widget.library, builder: (_, __) => Text('Library (${widget.library.tracks.length})')),
              ),
              ListenableBuilder(
                listenable: Starred.instance,
                builder: (_, __) => TextButton.icon(
                  style: _tight,
                  onPressed: _showStarred,
                  icon: const Icon(Ph.star, size: 16, color: Color(0xFFFFC83D)),
                  label: Text('Starred (${Starred.instance.items.length})'),
                ),
              ),
            ]),
            SizedBox(height: 10),
            InkWell(
              onLongPress: d.path == null ? null : () => _queueMenu(d.path!, playing: true),
              child: Row(children: [
                Icon(Ph.equalizer, color: _green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(d.loaded ? ((d.path != null && AutoFetch.instance.isStyle(d.path!)) ? 'MS  ${tidyName(d.title, artist: d.artist)}' : tidyName(d.title, artist: d.artist)) : '…',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _green, fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            Builder(builder: (_) {
              final who = d.artist.isNotEmpty ? d.artist : (d.path == null ? '' : _nameOf(d.path!).artist);
              if (!d.loaded || who.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(left: 32, top: 2),
                child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _dim, fontSize: 13)),
              );
            }),
            Padding(padding: const EdgeInsets.only(left: 32, top: 2), child: Wrap(spacing: 6, children: [
              _srcTag(d.path),
              if (d.path != null && AutoFetch.instance.isStyle(d.path!)) _styleTag(),
            ])),
            const Divider(height: 24, color: Color(0xFF2E2E33)),
            Row(children: [
              Text('Next up  ·  tap: blend in  ·  swipe left: remove', style: TextStyle(color: _dim, fontSize: 13)),
              const Spacer(),
              Text('${upcoming.length.clamp(0, _ahead)} of $_ahead ready',
                  style: TextStyle(color: upcoming.length >= _ahead ? _green : _dim, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 6),
            for (var i = 0; i < math.max(_ahead, math.min(upcoming.length, 5)); i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: i < upcoming.length
                    ? Dismissible(
                        key: ValueKey('q-${upcoming[i]}'),
                        direction: DismissDirection.endToStart,
                        confirmDismiss: (_) async {
                          if (!dj.automixRemove(upcoming[i])) _toast('That one is being mixed in right now.');
                          return false;
                        },
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 16),
                          color: const Color(0x33C0392B),
                          child: const Icon(Ph.deleteOutline),
                        ),
                        child: InkWell(
                        onLongPress: () => _queueMenu(upcoming[i]),
                        onTap: () {
                          final msg = dj.automixSkip(dj.automixPlayingDeck, prefer: upcoming[i], blend: 30);
                          if (msg != null) _toast(msg);
                        },
                        child: Row(children: [
                        Icon(_unknownKind(dj, upcoming[i]) ? Ph.helpOutline : Ph.checkCircle,
                            color: _unknownKind(dj, upcoming[i]) ? const Color(0xFFFFC83D) : _green, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text((AutoFetch.instance.isStyle(upcoming[i]) ? 'MS  ' : '') + tidyName(_nameOf(upcoming[i]).title, artist: _nameOf(upcoming[i]).artist), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
                            if (_nameOf(upcoming[i]).artist.isNotEmpty)
                              Text(_nameOf(upcoming[i]).artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _dim, fontSize: 13)),
                            if (dj.queueInfo(upcoming[i]).isNotEmpty)
                              Text(dj.queueInfo(upcoming[i]), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SideDeckTheme.accentB, fontSize: 13)),
                            Wrap(spacing: 6, children: [
                              _srcTag(upcoming[i]),
                              if (AutoFetch.instance.isStyle(upcoming[i])) _styleTag(),
                            ]),
                            if (_unknownKind(dj, upcoming[i]))
                              const Text('Genre unknown. Tap to play it', style: TextStyle(color: Color(0xFFFFC83D), fontSize: 13)),
                          ]),
                        ),
                      ])))
                    : Row(children: [
                        const SizedBox(width: 22, height: 22, child: Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2))),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              i == upcoming.length && status.isNotEmpty ? status : 'Finding track ${i + 1}…',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _dim)),
                        ),
                      ]),
              ),
          ]),
        );
  }

  Widget _actionRow() {
    final busy = AutoFetch.instance.manualBusy;
    final wait = _waitText();
    return Row(children: [
          _action(Ph.equalizer, 'EQ', () => _selSheetEq(), sel: _sel == 'EQ'),
          _action(Ph.search, 'Request', () => _selSheet('Request', 'Request a track', Column(children: [_requestBox(running: true), const SizedBox(height: 16), _importBox(), const SizedBox(height: 16), _makeSetBox(), const SizedBox(height: 16), _djBox(), const SizedBox(height: 16), _labelBox()])),
              sel: _sel == 'Request' || busy, sub: busy ? wait : null),
          _action(Ph.tune, 'Mixing', () => _selSheet('Mixing', 'Mixing', _MixBox(dj: widget.dj)), sel: _sel == 'Mixing'),
          _action(Ph.stopCircleOutlined, 'End set', () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (dc) => AlertDialog(
                title: const Text('End the set?'),
                content: const Text('The music stops and you go back to the genres.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Keep playing')),
                  FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('End set')),
                ],
              ),
            );
            if (ok == true) _flash('End set', _stop);
          }, sel: _sel == 'End set'),
          _action(Icons.more_horiz, 'More', _moreSheet,
              sel: _sel == 'My style' || _sel == 'Jump ahead' || (busy && AutoFetch.instance.isStyleRun),
              sub: (busy && AutoFetch.instance.isStyleRun) ? wait : null),
        ]);
  }

  /// The Booth buttons used now and then, each with a line saying what it does.
  Future<void> _moreSheet() async {
    final d = widget.dj.deck(widget.dj.automixPlayingDeck.clamp(0, 1));
    final path = d.path;
    final legend = path != null && Legends.instance.has(path);
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _panel,
      builder: (ctx) {
        Widget row(String id, IconData icon, String title, String about) => ListTile(
              leading: Icon(icon, color: SideDeckTheme.accentA),
              title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              subtitle: Text(about, style: TextStyle(fontSize: 13, color: _dim)),
              onTap: () => Navigator.pop(ctx, id),
            );
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            row('now', Ph.insights, 'Play my style now', 'Finds a track like the ones you starred.'),
            row('style', Ph.tune, 'My style settings', 'Choose what "my style" means.'),
            row('legend', Icons.emoji_events, legend ? 'Remove from Legends' : 'Save as a Legend', 'A Legend is kept for good and never deleted.'),
            row('jump', Ph.fastForward, 'Jump ahead', 'Skip forward to the next part of the mix.'),
          ]),
        );
      },
    );
    if (!mounted) return;
    switch (picked) {
      case 'now':
        if (StyleSettings.instance.chosen().isEmpty) {
          _toast('Star some tracks first. My style copies their sound.');
        } else {
          _press('style', 'Finding something in your style', () => _styleFallback(force: true), secs: 5);
        }
      case 'style':
        await _selSheet('My style', 'My style', _StyleBox(onPlayNow: () => _styleFallback(force: true), onMap: _artistMap));
      case 'legend':
        if (path == null || path.isEmpty) return;
        await Legends.instance.toggle(path);
        if (mounted) _toast(legend ? 'Removed from Legends.' : 'Saved as a Legend. It is kept for good and never deleted.');
      case 'jump':
        _flash('Jump ahead', _cut);
    }
  }

  Future<void> _selSheetEq() async {
    setState(() => _sel = 'EQ');
    try {
      await Future.sync(_openEq);
    } finally {
      if (mounted) setState(() => _sel = null);
    }
  }

  Widget _glass(Widget child, {double r = 5, EdgeInsets pad = const EdgeInsets.all(14)}) => ClipRRect(
        borderRadius: BorderRadius.circular(r),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: pad,
            decoration: ThemeSettings.instance.box(color: SideDeckTheme.bg.withValues(alpha: 0.7), size: 120),
            child: child,
          ),
        ),
      );

  /// Round glass button.
  Widget _orb(IconData icon, VoidCallback onTap, {String? tip, Color? color, double size = 46, bool sel = false, String? label}) {
    final orb = Tooltip(
      message: tip ?? '',
      child: InkWell(
        customBorder: ThemeSettings.instance.shapeBorder(size: size),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          width: size,
          height: size,
          decoration: ThemeSettings.instance.box(color: sel ? Color.lerp(Colors.black, SideDeckTheme.accentA, 0.45)! : Colors.black.withValues(alpha: 0.25), hot: sel, size: size),
          child: Icon(icon, size: size * 0.5, color: sel ? SideDeckTheme.accentA : (color ?? Colors.white)),
        ),
      ),
    );
    if (label == null) return orb;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      orb,
      const SizedBox(height: 3),
      Text(label.toUpperCase(), style: TextStyle(fontSize: 11.5, letterSpacing: 0.8, color: sel ? SideDeckTheme.accentA : _dim)),
    ]);
  }

  /// The dial: a ring that fills as the track plays, with play/pause inside.
  Widget _dial(DjController dj, double frac, double size) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              value: frac,
              strokeWidth: 5,
              backgroundColor: const Color(0x33FFFFFF),
              valueColor: const AlwaysStoppedAnimation(Color(0xFFE9DCB5)),
            ),
          ),
          InkWell(
            customBorder: const CircleBorder(),
            onTap: dj.automixPauseToggle,
            child: Container(
              width: size - 18,
              height: size - 18,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE9DCB5)),
              child: Icon(dj.automixPaused ? Ph.playArrow : Ph.pause, size: size * 0.45, color: Colors.black),
            ),
          ),
        ]),
      );

  Widget _starOrb(DjController dj, DeckState d) => ListenableBuilder(
        listenable: Starred.instance,
        builder: (_, __) {
          final n = _cleanNames(d);
          final on = Starred.instance.has(n.artist, n.title);
          return _orb(on ? Ph.star : Ph.starBorder, () => _press('star', null, () => _toggleStar(dj), secs: 1), sel: _sel == 'star',
              tip: on ? 'Remove star' : 'Star this track', color: on ? const Color(0xFFFFC83D) : null, label: on ? 'Starred' : 'Star');
        },
      );

  Widget _playing(DjController dj) {
    final d = dj.deck(dj.automixPlayingDeck.clamp(0, 1));
    final af = AutoFetch.instance;
    final genre = d.path == null ? '' : (dj.genreOf?.call(d.path!) ?? '');
    final status = af.running && af.status.isNotEmpty ? af.status : (dj.automixStatus ?? '');
    final upcoming = dj.automixUpcoming;
    final frac = d.duration > 0 ? (d.position / d.duration).clamp(0.0, 1.0) : 0.0;
    final visuals = ValueListenableBuilder<bool>(
      valueListenable: ScreenBrightness.lowPower,
      builder: (context, low, _) {
        final bars = Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 56),
          child: CustomPaint(painter: _WinampPainter(dj.spectrum, dj.spectrumPeak)),
        );
        return Stack(fit: StackFit.expand, children: [low ? bars : MilkdropView(levels: dj.spectrum, fallback: bars), _noteBadge()]);
      },
    );
    final chips = Wrap(spacing: 8, children: [
      if (genre.isNotEmpty) _chip(genre.toUpperCase()),
      if (d.bpm > 1) _chip('${(d.bpm * d.rate).round()} BPM'),
    ]);
    final tune = _orb(Ph.tune, () => _sheet('Visuals', const _VisualsBox()), tip: 'Visuals settings', size: 40);
    final title = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(d.loaded ? tidyName(d.title, artist: d.artist) : '…', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      if (d.artist.isNotEmpty) Text(d.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: _dim)),
      Text('${_mmss(d.position)} / ${_mmss(d.duration)}', style: TextStyle(fontSize: 13, color: _dim)),
    ]);

    return LayoutBuilder(builder: (context, box) {
      final land = box.maxWidth > box.maxHeight;
      if (land) {
        _drawerUp = false; // no panel in landscape
        // Landscape: only the visuals, with the track name and genre.
        return Stack(fit: StackFit.expand, children: [
          ClipRRect(borderRadius: BorderRadius.circular(5), child: visuals),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 36, 20, 16),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xCC000000)],
                  ),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Text(
                      d.loaded ? (d.artist.isNotEmpty ? '${d.artist} - ${tidyName(d.title, artist: d.artist)}' : tidyName(d.title)) : '…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: SideDeckTheme.label, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: .8),
                    ),
                  ),
                  if (genre.isNotEmpty) ...[const SizedBox(width: 12), _chip(genre.toUpperCase())],
                ]),
              ),
            ),
          ),
        ]);
      }
      // Portrait: visuals behind everything; a glass drawer slides up over them.
      return Stack(fit: StackFit.expand, children: [
        ClipRRect(borderRadius: BorderRadius.circular(5), child: visuals),
        // Visibility, not "if": the panel must keep its place in the list.
        Positioned(left: 12, top: 12, child: Visibility(visible: !_drawerUp, child: chips)),
        Positioned(right: 8, top: 8, child: Visibility(visible: !_drawerUp, child: tune)),
        NotificationListener<DraggableScrollableNotification>(
          onNotification: (n) {
            final up = n.extent > 0.82;
            if (up != _drawerUp) setState(() => _drawerUp = up);
            return false;
          },
          child: DraggableScrollableSheet(
          initialChildSize: 0.44,
          minChildSize: 0.26,
          maxChildSize: 0.94,
          builder: (context, sc) => ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                color: const Color(0xCC0B0B10),
                child: ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 8, 16, 84), children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 12),
                  title,
                  if (widget.dj.playlistActive)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        Icon(Ph.libraryMusic, size: 16, color: SideDeckTheme.accentA),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text('Playlist ${widget.dj.playlistPos} of ${widget.dj.playlist!.length}, in order',
                              style: TextStyle(color: SideDeckTheme.accentA, fontWeight: FontWeight.w700)),
                        ),
                        TextButton(style: _tight, onPressed: widget.dj.automixPlaylistStop, child: const Text('Stop playlist')),
                      ]),
                    ),
                  const SizedBox(height: 14),
                  Wrap(alignment: WrapAlignment.spaceEvenly, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 10, children: [
                    _orb(Ph.arrowBack, () => _press('back', null, () => setState(() => _showChooser = true), secs: 1), tip: 'Back to genres', sel: _sel == 'back', label: 'Genres'),
                    _dial(dj, frac, 84),
                    _orb(Ph.skipNext, () => _press('skip', 'Mixing to next track', _skip, secs: 8), tip: 'Next track, blended in', sel: _sel == 'skip', label: 'Next'),
                    _starOrb(dj, d),
                    _orb(Ph.close, () => _press('swap', 'Swapping this track', _dislikeNow, secs: 8), tip: "Don't like it: swap it now", color: const Color(0xFFB05A4A), sel: _sel == 'swap', label: 'Swap'),
                  ]),
                  const SizedBox(height: 16),
                  _actionRow(),
                  const SizedBox(height: 14),
                  _queueCard(dj, d, upcoming, status),
                ]),
              ),
            ),
          ),
        ),
        ),
      ]);
    });
  }

  Widget _chip(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(5)),
        child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
      );
}

/// Bars made of small blocks, green at the bottom to red at the top, with a
/// falling cap on each: the old Winamp look.
class _WinampPainter extends CustomPainter {
  _WinampPainter(this.levels, this.peaks);

  final List<double> levels;
  final List<double> peaks;

  @override
  void paint(Canvas canvas, Size size) {
    final n = levels.length;
    if (n == 0 || size.width <= 0 || size.height <= 0) return;
    const gap = 4.0;
    final barW = (size.width - gap * (n - 1)) / n;
    const segs = 16;
    final segH = size.height / segs;
    final paint = Paint();
    for (var i = 0; i < n; i++) {
      final x = i * (barW + gap);
      final lit = (levels[i].clamp(0.0, 1.0) * segs).round();
      for (var j = 0; j < segs; j++) {
        final f = j / (segs - 1);
        final on = j < lit;
        final base = f < 0.55
            ? const Color(0xFF5C8A57)
            : (f < 0.82 ? const Color(0xFFB0A04A) : const Color(0xFFA9503F));
        paint.color = on ? base : base.withValues(alpha: 0.08);
        final y = size.height - (j + 1) * segH;
        canvas.drawRect(Rect.fromLTWH(x, y + 1, barW, segH - 2), paint);
      }
      final pk = (peaks[i].clamp(0.0, 1.0) * segs).round().clamp(1, segs);
      paint.color = const Color(0x99C9C3B5);
      canvas.drawRect(Rect.fromLTWH(x, size.height - pk * segH + 1, barW, 2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WinampPainter old) => true;
}

class _EqPage extends StatefulWidget {
  const _EqPage({required this.dj});
  final DjController dj;

  @override
  State<_EqPage> createState() => _EqPageState();
}

class _EqPageState extends State<_EqPage> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    // The whole screen, like a piece of kit.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    AppMode.applyOrientation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F1012),
      body: EqualiserView(dj: widget.dj, full: true),
    );
  }
}


/// MilkDrop settings: intensity, change timer and a preset list.
class _VisualsBox extends StatefulWidget {
  const _VisualsBox();
  @override
  State<_VisualsBox> createState() => _VisualsBoxState();
}

class _VisualsBoxState extends State<_VisualsBox> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final m = MilkdropSettings.instance;
    return ListenableBuilder(
      listenable: m,
      builder: (_, __) {
        final shown = m.names.where((n) => n.toLowerCase().contains(_q.toLowerCase())).take(60).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Text('Visual style', style: TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Modern')),
                ButtonSegment(value: false, label: Text('Classic')),
              ],
              selected: {m.modern},
              onSelectionChanged: (v) => m.set(modernV: v.first),
            ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Calm look'),
            subtitle: const Text('Soft colours and gentle movement, less psychedelic'),
            value: m.calm,
            onChanged: (v) => m.set(calmV: v),
          ),
          const MilkdropPhotoControls(),
          Text('Intensity: ${m.intensity < 0.2 ? 'very calm' : m.intensity < 0.45 ? 'calm' : m.intensity < 0.7 ? 'medium' : m.intensity < 0.9 ? 'high' : 'wild'}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Slider(value: m.intensity, onChanged: (v) => m.set(i: v)),
          Text('Brightness: ${(m.dim * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w700)),
          Slider(value: m.dim, min: 0.1, max: 1, onChanged: (v) => m.set(dimV: v)),
          const Text('Speed (frames per second)', style: TextStyle(fontWeight: FontWeight.w700)),
          Wrap(spacing: 8, children: [
            for (final f in const [5, 10, 15, 20, 30, 45, 60])
              ChoiceChip(label: Text('$f'), selected: m.fps == f, onSelected: (_) => m.set(fpsV: f)),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Smooth blending'),
            subtitle: const Text('At a low speed, fade between pictures'),
            value: m.blend,
            onChanged: (v) => m.set(blendV: v),
          ),
          const SizedBox(height: 8),
          const MilkdropPaceControls(),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: m.next,
                icon: const Icon(Ph.skipNext),
                label: const Text('Next picture'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: m.preset == null ? null : () => m.set(shuffle: true),
                icon: const Icon(Ph.shuffle),
                label: Text(m.preset == null ? 'Shuffling' : 'Back to shuffle'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Text(m.preset == null ? 'Pick a preset (or leave it shuffling)' : 'Showing: ${m.preset}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          TextField(
            decoration: const InputDecoration(hintText: 'Search presets', prefixIcon: Icon(Ph.search)),
            onChanged: (v) => setState(() => _q = v),
          ),
          SizedBox(
            height: 220,
            child: ListView(children: [
              for (final n in shown)
                ListTile(
                  dense: true,
                  title: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: m.preset == n ? const Icon(Ph.check, color: Color(0xFFFF5A2B)) : null,
                  onTap: () => m.set(pick: n),
                ),
            ]),
          ),
        ]);
      },
    );
  }
}


/// How tracks are mixed: when the mix out starts, where the next track comes
/// in, and whether a track may be changed early. Saved on the phone.
class MixSettings {
  MixSettings._();
  static final MixSettings instance = MixSettings._();
  double fade = 24; // seconds of blend, starting this long before the end
  double offset = 10; // seconds into the next track
  double early = 0; // 0 = full tracks, else minimum seconds before an early change
  double blend = 30; // 0 = automatic, else seconds the blend itself lasts
  FlowArc arc = FlowArc.off; // shape of the set
  double length = 60; // minutes the set shape is spread over
  TransitionStyle style = TransitionStyle.auto;
  bool drift = false; // move smoothly between related genres
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      fade = p.getDouble('mix_fade') ?? 24;
      offset = p.getDouble('mix_offset') ?? 10;
      early = p.getDouble('mix_early') ?? 0;
      blend = p.getDouble('mix_blend') ?? 30;
      arc = FlowArc.values[(p.getInt('mix_arc') ?? 0).clamp(0, FlowArc.values.length - 1)];
      length = (p.getDouble('mix_length') ?? 60).clamp(15, 480).toDouble();
      style = TransitionStyle.values[(p.getInt('mix_style') ?? 0).clamp(0, TransitionStyle.values.length - 1)];
      drift = p.getBool('mix_drift') ?? false;
      _loaded = true;
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('mix_drift', drift);
      await p.setDouble('mix_fade', fade);
      await p.setDouble('mix_offset', offset);
      await p.setDouble('mix_early', early);
      await p.setDouble('mix_blend', blend);
      await p.setInt('mix_arc', arc.index);
      await p.setDouble('mix_length', length);
      await p.setInt('mix_style', style.index);
    } catch (_) {}
  }

  void apply(DjController dj) {
    dj.setMixTiming(fade: fade, startOffset: offset, earlyAfter: early, blend: blend);
    dj.earlyEndAfter = early;
    dj.automixStyle = style;
    dj.setFlowArc(arc, lengthMinutes: length);
    AutoFetch.instance.hold.stay = GenreHold.stayFor(length, journey: arc == FlowArc.journey);
    save();
  }
}

class _MixBox extends StatefulWidget {
  const _MixBox({required this.dj});
  final DjController dj;
  @override
  State<_MixBox> createState() => _MixBoxState();
}

class _MixBoxState extends State<_MixBox> {
  final m = MixSettings.instance;
  static const _lengths = <(double, String)>[
    (15, '15 min'), (30, '30 min'), (45, '45 min'), (60, '1 hr'), (90, '1½ hrs'), (120, '2 hrs'), (180, '3 hrs'), (240, '4 hrs'),
  ];
  bool _customLength = false;
  static String _hm(double minutes) {
    final t = minutes.round();
    return t < 60 ? '$t min' : '${t ~/ 60} hr${t % 60 == 0 ? '' : ' ${t % 60} min'}';
  }

  @override
  void initState() {
    super.initState();
    widget.dj.loadAutoKey().then((_) {
      if (mounted) setState(() {});
    });
    m.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _chg(VoidCallback f) {
    setState(f);
    m.apply(widget.dj);
  }

  @override
  Widget build(BuildContext context) {
    final dj = widget.dj;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Set style', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 8, children: [
        for (final a in FlowArc.values) ChoiceChip(label: Text(a.label), selected: m.arc == a, onSelected: (_) => _chg(() => m.arc = a)),
      ]),
      Text(m.arc.blurb, style: const TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      const SizedBox(height: 8),
      const Text('Set length', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 8, children: [
        for (final e in _lengths)
          ChoiceChip(
            label: Text(e.$2),
            selected: !_customLength && m.length == e.$1,
            onSelected: (_) => _chg(() {
              _customLength = false;
              m.length = e.$1;
            }),
          ),
        ChoiceChip(
          label: const Text('Custom'),
          selected: _customLength || !_lengths.any((e) => e.$1 == m.length),
          onSelected: (_) => setState(() => _customLength = true),
        ),
      ]),
      if (_customLength || !_lengths.any((e) => e.$1 == m.length))
        // 15 minutes to 8 hours, in steps of 5.
        Slider(
          value: m.length,
          min: 15,
          max: 480,
          divisions: 93,
          label: _hm(m.length),
          onChanged: (v) => _chg(() => m.length = v.roundToDouble()),
        ),
      Text(m.arc == FlowArc.off ? 'Length shapes the set once a set style is picked.' : 'The set style is spread over ${_hm(m.length)}. Music carries on after that.',
          style: const TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      const SizedBox(height: 8),
      const Text('Transition style', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 8, children: [
        for (final t in TransitionStyle.values) ChoiceChip(label: Text(t.label), selected: m.style == t, onSelected: (_) => _chg(() => m.style = t)),
      ]),
      Text(m.style.blurb, style: const TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      const Divider(),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Mix up genres smoothly', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text('Every six tracks, move on to a related genre and artist. Needs downloads on.'),
        value: m.drift,
        onChanged: (v) => _chg(() => m.drift = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Auto sync', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text('Match the BPMs of the two tracks while they mix'),
        value: dj.autoSyncOn,
        onChanged: (v) => setState(() => dj.setAutoSync(v)),
      ),
      Text('Auto FX: ${dj.autoFxLevel == 0 ? 'off' : '${dj.autoFxLevel} of 10'}', style: const TextStyle(fontWeight: FontWeight.w700)),
      Slider(
        value: dj.autoFxLevel.toDouble(),
        max: 10,
        divisions: 10,
        label: '${dj.autoFxLevel}',
        onChanged: (v) => setState(() => dj.setAutoFxLevel(v.round())),
      ),
      const Text('1-3 filter only · 4-6 adds echo and reverb · 7-10 adds spiral, roll and build-ups',
          style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Auto key match', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text('Shift a clashing next track up or down a semitone or two so the keys fit'),
        value: dj.autoKeyOn,
        onChanged: (v) => setState(() => dj.setAutoKey(v)),
      ),
      const SizedBox(height: 4),
      for (final e in [(dj.automixPlayingDeck, 'Playing track key'), (1 - dj.automixPlayingDeck, 'Next track key')])
        ListenableBuilder(
          listenable: dj,
          builder: (_, __) {
            final d = dj.deck(e.$1);
            return Row(children: [
              Expanded(child: Text(e.$2, style: const TextStyle(fontWeight: FontWeight.w700))),
              IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => dj.setKeyShift(e.$1, d.keyShift - 1)),
              SizedBox(
                width: 64,
                child: Center(
                  child: GestureDetector(
                    onTap: () => dj.setKeyShift(e.$1, 0),
                    child: Text(d.keyShift == 0 ? 'Original' : '${d.keyShift > 0 ? '+' : ''}${d.keyShift} key', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
              IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => dj.setKeyShift(e.$1, d.keyShift + 1)),
            ]);
          },
        ),
      const Text('Up or down one key (semitone) per press; tap the middle to reset. Tempo stays the same.',
          style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      const Divider(),
      SizedBox(height: 70, child: CustomPaint(painter: _MixPainter(m.blend > 0 ? math.max(m.blend, m.fade) : m.fade, m.offset))),
      const SizedBox(height: 8),
      Text('Mix out: starts ${m.fade.round()} s before the end', style: const TextStyle(fontWeight: FontWeight.w700)),
      Slider(value: m.fade, min: 4, max: 60, divisions: 28, label: '${m.fade.round()} s', onChanged: (v) => _chg(() => m.fade = v)),
      Text(m.blend == 0 ? 'Blend length: auto (matches the mix-out time)' : 'Blend length: ${m.blend.round()} s', style: const TextStyle(fontWeight: FontWeight.w700)),
      Slider(value: m.blend, min: 0, max: 90, divisions: 45, label: m.blend == 0 ? 'Auto' : '${m.blend.round()} s', onChanged: (v) => _chg(() => m.blend = v)),
      const Text('How long the two tracks overlap. Short is a quick swap, long is a slow blend. Fast and slow tempos may still shorten it.',
          style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
      const SizedBox(height: 4),
      Text('Mix in: next track comes in ${m.offset.round()} s from its start', style: const TextStyle(fontWeight: FontWeight.w700)),
      Slider(value: m.offset, min: 0, max: 60, divisions: 30, label: '${m.offset.round()} s', onChanged: (v) => _chg(() => m.offset = v)),
      const SizedBox(height: 4),
      const Text('Change track', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Wrap(spacing: 8, children: [
        for (final e in const [(0.0, 'Full tracks'), (180.0, 'After 3 min'), (240.0, 'After 4 min'), (120.0, 'After 2 min')])
          ChoiceChip(label: Text(e.$2), selected: m.early == e.$1, onSelected: (_) => _chg(() => m.early = e.$1)),
      ]),
      const SizedBox(height: 4),
      const Text('Full tracks plays each one to its mix point. The others let it change early at a quiet spot once the track has played that long.',
          style: TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
    ]);
  }
}

/// Two bars: the track going out (its last seconds marked) and the next one
/// coming in, lined up so the overlap is the mix.
class _MixPainter extends CustomPainter {
  _MixPainter(this.fade, this.offset);
  final double fade, offset;
  @override
  void paint(Canvas c, Size s) {
    const total = 300.0; // a 5-minute window
    final w = s.width;
    double x(double sec) => w * (sec / total);
    final outEnd = 240.0;
    final inStart = outEnd - fade;
    final paintOut = Paint()..color = const Color(0xFF6B6558);
    final paintMix = Paint()..color = const Color(0xFFE9DCB5);
    final paintIn = Paint()..color = const Color(0xFFFFC83D);
    final r = Radius.circular(6);
    c.drawRRect(RRect.fromLTRBR(0, 4, x(outEnd), 26, r), paintOut);
    c.drawRRect(RRect.fromLTRBR(x(inStart), 4, x(outEnd), 26, r), paintMix);
    c.drawRRect(RRect.fromLTRBR(x(inStart), 40, w, 62, r), paintIn);
    // Where the music of the new track really starts (its own offset).
    c.drawRect(Rect.fromLTWH(x(inStart), 40, math.max(2, x(0)), 22), Paint()..color = const Color(0x00000000));
    final tp = TextPainter(
      text: TextSpan(text: 'out', style: const TextStyle(color: Colors.white, fontSize: 12)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, const Offset(8, 9));
    final tp2 = TextPainter(
      text: TextSpan(text: 'mix ${fade.round()} s', style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
    )..layout();
    if (x(fade) > tp2.width + 8) tp2.paint(c, Offset(x(inStart) + 6, 9));
    final tp3 = TextPainter(
      text: TextSpan(text: 'next track (in at ${offset.round()} s)', style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp3.paint(c, Offset(x(inStart) + 6, 45));
  }

  @override
  bool shouldRepaint(_MixPainter o) => o.fade != fade || o.offset != offset;
}


/// Settings for music chosen in the style of the starred tracks.
class StyleSettings {
  StyleSettings._();
  static final StyleSettings instance = StyleSettings._();
  int mode = 1; // 0 off, 1 only when nothing else is waiting, 2 mixed in regularly
  int everyMin = 6; // for mode 2: at most one every N minutes
  int adventure = 1; // 0 close to my stars, 1 similar artists, 2 further out
  double bpmTol = 12; // % either side of the starred tempo for library picks
  bool matchGenre = true;
  bool download = true; // may fetch new tracks (else library only)
  final Set<String> excluded = {}; // starred tracks left out (by key)
  final ValueNotifier<String> lastNote = ValueNotifier('Nothing picked yet.');
  double bpmFrom = 0; // 0 = automatic from the starred tracks
  double bpmTo = 0;
  bool _loaded = false;

  /// The starred tracks that define the style.
  List<StarredTrack> chosen() => [for (final t in Starred.instance.items) if (!excluded.contains(t.key)) t];

  Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      excluded
        ..clear()
        ..addAll(p.getStringList('style_excl') ?? const []);
      bpmFrom = p.getDouble('style_bpm_from') ?? 0;
      bpmTo = p.getDouble('style_bpm_to') ?? 0;
      mode = p.getInt('style_mode') ?? 1;
      everyMin = p.getInt('style_every') ?? 6;
      adventure = p.getInt('style_adv') ?? 1;
      bpmTol = p.getDouble('style_bpm') ?? 12;
      matchGenre = p.getBool('style_genre') ?? true;
      download = p.getBool('style_dl') ?? true;
      _loaded = true;
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('style_excl', excluded.toList());
      await p.setDouble('style_bpm_from', bpmFrom);
      await p.setDouble('style_bpm_to', bpmTo);
      await p.setInt('style_mode', mode);
      await p.setInt('style_every', everyMin);
      await p.setInt('style_adv', adventure);
      await p.setDouble('style_bpm', bpmTol);
      await p.setBool('style_genre', matchGenre);
      await p.setBool('style_dl', download);
    } catch (_) {}
  }
}

class _StyleBox extends StatefulWidget {
  const _StyleBox({required this.onPlayNow, required this.onMap});
  final VoidCallback onPlayNow;
  final VoidCallback onMap;
  @override
  State<_StyleBox> createState() => _StyleBoxState();
}

class _StyleBoxState extends State<_StyleBox> {
  final st = StyleSettings.instance;
  @override
  void initState() {
    super.initState();
    st.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _chg(VoidCallback f) {
    setState(f);
    st.save();
  }

  @override
  Widget build(BuildContext context) {
    final n = st.chosen().length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: SideDeckTheme.accentA), borderRadius: BorderRadius.circular(4)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('WHAT MY STYLE DOES',
              style: TextStyle(fontFamily: SideDeckTheme.label, fontWeight: FontWeight.w700, fontSize: 16, letterSpacing: 1.4, color: SideDeckTheme.accentA)),
          const SizedBox(height: 6),
          const Text(
              'Star the tracks you love (the star button while a track plays). My style learns their genre, tempo and artists, '
              'then picks more music like them. It plays tracks you already have first. If there are none, it finds similar artists online and downloads them.\n'
              'Use it when the genre queue runs dry, or mix it in regularly below. Tick which starred tracks count, and set how far from them it may roam.',
              style: TextStyle(fontSize: 14)),
          const SizedBox(height: 8),
          Text(
              n == 0
                  ? 'You have no starred tracks yet. Star a few and come back.'
                  : 'Using $n starred track${n == 1 ? '' : 's'} · ${st.mode == 0 ? 'Off' : (st.mode == 1 ? 'About every 3 min, when a queue slot is free' : 'Mixed in about every ${st.everyMin} min')}',
              style: TextStyle(color: SideDeckTheme.accentB, fontWeight: FontWeight.w600)),
          ValueListenableBuilder<String>(
            valueListenable: st.lastNote,
            builder: (_, v, __) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Last pick: $v', style: const TextStyle(fontSize: 13, color: Color(0xFFB4B0A8))),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () {
          Navigator.pop(context);
          widget.onMap();
        },
        icon: const Icon(Icons.hub_outlined),
        label: const Text('Artist map: find who sounds like who'),
      ),
      const SizedBox(height: 12),
      const Text('Starred tracks to use', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 8, children: [
        for (final g in {for (final t in Starred.instance.items) if (t.genre.isNotEmpty) t.genre}.toList()..sort())
          ActionChip(
            avatar: Icon(
              Starred.instance.items.where((t) => t.genre == g).every((t) => !st.excluded.contains(t.key))
                  ? Ph.checkBox
                  : Ph.checkBoxOutlineBlank,
              size: 18,
            ),
            label: Text(g),
            onPressed: () => _chg(() {
              final of = Starred.instance.items.where((t) => t.genre == g).toList();
              final allOn = of.every((t) => !st.excluded.contains(t.key));
              for (final t in of) {
                allOn ? st.excluded.add(t.key) : st.excluded.remove(t.key);
              }
            }),
          ),
      ]),
      SizedBox(
        height: math.min(200, 56.0 * Starred.instance.items.length),
        child: ListView(children: [
          for (final t in Starred.instance.items)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: !st.excluded.contains(t.key),
              onChanged: (v) => _chg(() => v == true ? st.excluded.remove(t.key) : st.excluded.add(t.key)),
              title: Text('${t.artist.isEmpty ? '' : '${t.artist} - '}${tidyName(t.title, artist: t.artist)}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([if (t.genre.isNotEmpty) t.genre, if (t.bpm > 0) '${t.bpm} BPM'].join('  ·  ')),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: Text(st.bpmFrom > 0 ? 'Tempo range: ${st.bpmFrom.round()} to ${st.bpmTo.round()} BPM' : 'Tempo range: automatic',
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        Switch(
          value: st.bpmFrom > 0,
          onChanged: (v) => _chg(() {
            if (v) {
              st.bpmFrom = 120;
              st.bpmTo = 130;
            } else {
              st.bpmFrom = st.bpmTo = 0;
            }
          }),
        ),
      ]),
      if (st.bpmFrom > 0)
        RangeSlider(
          values: RangeValues(st.bpmFrom, st.bpmTo),
          min: 60,
          max: 200,
          labels: RangeLabels('${st.bpmFrom.round()}', '${st.bpmTo.round()}'),
          onChanged: (v) => _chg(() {
            st.bpmFrom = v.start.roundToDouble();
            st.bpmTo = v.end.roundToDouble();
          }),
        ),
      const SizedBox(height: 8),
      const Text('When to use it', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 8, children: [
        for (final e in const [(0, 'Off'), (1, 'Every few minutes (about 3)'), (2, 'Mixed in regularly')])
          ChoiceChip(label: Text(e.$2), selected: st.mode == e.$1, onSelected: (_) => _chg(() => st.mode = e.$1)),
      ]),
      if (st.mode == 2) ...[
        Text('About one every ${st.everyMin} min', style: const TextStyle(fontWeight: FontWeight.w700)),
        Slider(value: st.everyMin.toDouble(), min: 2, max: 20, divisions: 18, onChanged: (v) => _chg(() => st.everyMin = v.round())),
      ],
      const SizedBox(height: 4),
      Text('Adventure: ${const ['close to my stars', 'similar artists', 'further out'][st.adventure]}',
          style: const TextStyle(fontWeight: FontWeight.w700)),
      Slider(value: st.adventure.toDouble(), min: 0, max: 2, divisions: 2, onChanged: (v) => _chg(() => st.adventure = v.round())),
      Text('Tempo: within ${st.bpmTol.round()}% of my starred tracks', style: const TextStyle(fontWeight: FontWeight.w700)),
      Slider(value: st.bpmTol, min: 3, max: 30, divisions: 27, onChanged: (v) => _chg(() => st.bpmTol = v)),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Match genre'),
        value: st.matchGenre,
        onChanged: (v) => _chg(() => st.matchGenre = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Download new tracks'),
        subtitle: const Text('Off = only use music already on the phone'),
        value: st.download,
        onChanged: (v) => _chg(() => st.download = v),
      ),
      const SizedBox(height: 4),
      FilledButton.icon(
        onPressed: n == 0
            ? null
            : () {
                Navigator.pop(context);
                widget.onPlayNow();
              },
        icon: const Icon(Ph.insights),
        label: const Text('Play something in my style now'),
      ),
    ]);
  }
}
