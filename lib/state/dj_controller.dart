import 'package:flutter/services.dart';
import 'package:sidedeck/state/eq_presets.dart';
import 'package:sidedeck/debug/debug_log.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:sidedeck/mac/mac_sync.dart';

import 'package:sidedeck/engine/audio_check.dart';
import 'package:sidedeck/engine/tags.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidedeck/engine/analysis_cache.dart';
import 'package:sidedeck/automix/set_flow.dart';
import 'package:sidedeck/automix/genre_family.dart';
import 'package:sidedeck/automix/auto_fx.dart';
import 'package:sidedeck/automix/picked_fit.dart';
import 'package:sidedeck/automix/transition_style.dart';
import 'package:sidedeck/engine/mix_data.dart';
import 'package:sidedeck/state/avoids.dart';
import 'package:sidedeck/state/screen_brightness.dart';
import 'package:sidedeck/state/dislikes.dart';
import 'package:sidedeck/suggest/harmony.dart';
import 'package:sidedeck/engine/native_engine.dart';
import 'package:sidedeck/engine/track_analyzer.dart';
import 'package:sidedeck/engine/usb_output.dart';
import 'package:sidedeck/state/automix_math.dart';
import 'package:sidedeck/state/break_detect.dart';

class DeckState {
  String? path;
  String title = 'Empty';
  String artist = '';
  bool loaded = false;
  bool playing = false;
  bool loopEnabled = false;
  double loopBars = 1;
  double loopStart = 0;
  double loopEnd = 0;
  double position = 0;
  double duration = 0;
  double bpm = 0;
  int key = -1;
  double rate = 1;
  // Key lock keeps the pitch fixed when tempo changes. The engine starts with
  // it on, so the app starts with it on too.
  bool keylock = true;
  /// Whole semitones the key is moved up or down (needs key lock on).
  int keyShift = 0;
  /// Deck is sent to the headphone cue bus.
  bool cue = false;

  /// The key as it sounds now: the detected key moved by [keyShift].
  int get soundingKey {
    if (key < 0 || key > 23) return key;
    final minor = key >= 12;
    final root = ((key % 12 + keyShift) % 12 + 12) % 12;
    return root + (minor ? 12 : 0);
  }
  /// Hot cue times in seconds, -1 when not set. Eight pads per deck.
  final List<double> hotcues = List<double>.filled(8, -1);
  bool synced = false;
  double beatOffset = 0;
  double gain = 1;
  double fader = 1;
  double filter = 0;
  double eqLow = 0;
  double eqMid = 0;
  double eqHigh = 0;
  Float32List waveMin = Float32List(0);
  Float32List waveMax = Float32List(0);
}

class DjController extends ChangeNotifier {
  DjController() {
    _engine = NativeEngine.open();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) => _tick());
    if (!_engine.started) {
      engineError = 'Audio engine failed to start.';
    }
    restoreSamples();
    loadDeckSetting();
    _loadMasterEq();
    if (Platform.isAndroid) {
      _usbSub = UsbOutput.events().listen(_onUsbEvent);
    }
  }

  late final NativeEngine _engine;
  late final Timer _ticker;
  StreamSubscription<UsbHotplugEvent>? _usbSub;
  final AnalysisCache _analysisCache = AnalysisCache.instance;
  final Set<int> _declinedMixerIds = {};

  final DeckState deckA = DeckState();
  final DeckState deckB = DeckState();
  final DeckState deckC = DeckState();
  final DeckState deckD = DeckState();
  static const int deckCount = 4;
  double xfader = 0.5;
  double master = 1.0;
  double blend = 1.0; // the home screen widget's radio blend, on top of master
  bool externalMixer = false;
  String usbDeviceName = '';
  int usbDeviceId = 0;
  UsbMixerOffer? mixerOffer;
  String? engineError;
  int? loadingDeck;
  String? loadingTitle;
  String? loadingPath;

  // Master graphic equaliser (10 bands) and spectrum analyser (14 bands).
  static const int eqBandCount = 10;
  static const int spectrumBandCount = NativeEngine.spectrumBands;
  final List<double> eqBands = List<double>.filled(eqBandCount, 0);
  final List<double> spectrum = List<double>.filled(spectrumBandCount, 0);
  final List<double> spectrumPeak = List<double>.filled(spectrumBandCount, 0);
  final List<int> _peakHold = List<int>.filled(spectrumBandCount, 0);
  bool spectrumOn = false;
  bool effectsOn = false;
  bool stripOn = false; // compact spectrum strip at the top of the controller

  /// The party effects need the levels too, even off the equaliser screen.
  void setEffectsOn(bool on) {
    effectsOn = on;
  }

  // Master effect: 0 off, 1 echo, 2 reverb, 3 flanger.
  int fxType = 0;
  double fxAmount = 0.5;
  double fxBeats = 0.5; // echo length / flanger speed

  double _heardBpm() {
    for (var i = 0; i < deckCount; i++) {
      final d = deck(i);
      if (d.playing && d.bpm > 1) return d.bpm * d.rate;
    }
    return 120;
  }

  // ---- Mix recording and tracklist.
  bool recording = false;
  double recordSeconds = 0;
  String? lastRecordingPath;
  final List<(double, String)> _trackLog = [];
  final List<String> _loggedFor = ['', '', '', ''];
  String? recordDirectory;

  /// Starts recording the master output into [dir]. Returns the file path,
  /// or null if it could not start.
  String? startRecording(String dir) {
    if (recording) return null;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final path = '$dir/BeatDeck mix ${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}.${two(now.minute)}.wav';
    if (!_engine.recordStart(path)) return null;
    recording = true;
    recordSeconds = 0;
    lastRecordingPath = path;
    _trackLog.clear();
    for (var i = 0; i < 4; i++) {
      _loggedFor[i] = '';
    }
    // Anything already playing starts the list.
    for (var i = 0; i < deckCount; i++) {
      if (deck(i).playing) _logTrack(i);
    }
    notifyListeners();
    return path;
  }

  /// Stops recording and writes a tracklist text file next to the audio.
  String? stopRecording() {
    if (!recording) return null;
    _engine.recordStop();
    recording = false;
    final path = lastRecordingPath;
    if (path != null && _trackLog.isNotEmpty) {
      String ts(double s) {
        final m = (s ~/ 60).toString().padLeft(2, '0');
        final sec = (s.floor() % 60).toString().padLeft(2, '0');
        return '$m:$sec';
      }
      final text = [
        for (final e in _trackLog) '${ts(e.$1)}  ${e.$2}',
      ].join('\n');
      try {
        File(path.replaceFirst(RegExp(r'\.wav$'), '.txt'))
            .writeAsStringSync('$text\n');
      } catch (_) {}
    }
    notifyListeners();
    return path;
  }

  void _logTrack(int deckIndex) {
    if (!recording) return;
    final d = deck(deckIndex);
    final id = d.path ?? d.title;
    if (_loggedFor[deckIndex] == id) return;
    _loggedFor[deckIndex] = id;
    final name = d.artist.isEmpty ? d.title : '${d.artist} - ${d.title}';
    _trackLog.add((_engine.recordSeconds(), name));
  }

  /// The eight effect pads. Each pad holds one effect; any pad can be given
  /// any effect.
  static const fxNames = [
    'ECHO', 'REVERB', 'FLANGER', 'PHASER', 'LOWPASS', 'GATE', 'NOISE', 'ROLL',
    'HIPASS', 'BRAKE', 'DUB', 'SPIRAL', 'REPEAT', 'CRUSH', 'TAPE',
  ];
  final List<List<int>> padFx =
      List.generate(4, (_) => List<int>.generate(8, (i) => i));
  final List<Set<int>> deckFxOn = List.generate(4, (_) => <int>{});

  final List<Set<int>> _deckFxLast = List.generate(4, (_) => <int>{});

  /// Jump-pad double tap: switches this deck's effects off, or back on (the
  /// ones last used, else echo). [beats] sets the effect length/speed.
  void toggleDeckFxAll(int deckIndex, {double? beats}) {
    final on = deckFxOn[deckIndex];
    if (on.isNotEmpty) {
      _deckFxLast[deckIndex] = {...on};
      on.clear();
    } else {
      on.addAll(_deckFxLast[deckIndex].isEmpty ? {0} : _deckFxLast[deckIndex]);
      if (beats != null) fxBeats = beats;
    }
    _applyDeckFx(deckIndex);
    notifyListeners();
  }

  void toggleDeckFx(int deckIndex, int pad) {
    final e = padFx[deckIndex][pad];
    final on = deckFxOn[deckIndex];
    if (!on.add(e)) on.remove(e);
    _applyDeckFx(deckIndex);
    notifyListeners();
  }

  // ---- The effects rack: acts on both decks, so it carries through a mix ---
  double fxLabFilter = 0;

  bool fxLabOn(int fx) => deckFxOn[0].contains(fx);

  void fxLabSet(int fx, bool on) {
    for (var i = 0; i < 2; i++) {
      on ? deckFxOn[i].add(fx) : deckFxOn[i].remove(fx);
      _applyDeckFx(i);
    }
    notifyListeners();
  }

  void fxLabSetFilter(double v) {
    fxLabFilter = v;
    for (var i = 0; i < 2; i++) {
      setFilter(i, v);
    }
  }

  void fxLabClear() {
    for (var i = 0; i < 2; i++) {
      deckFxOn[i].clear();
      _applyDeckFx(i);
    }
    if (fxLabFilter != 0) fxLabSetFilter(0);
    notifyListeners();
  }

  void assignPadFx(int deckIndex, int pad, int effect) {
    deckFxOn[deckIndex].remove(padFx[deckIndex][pad]);
    padFx[deckIndex][pad] = effect.clamp(0, fxNames.length - 1);
    _applyDeckFx(deckIndex);
    notifyListeners();
  }

  void _applyDeckFx(int deckIndex) {
    var mask = 0;
    for (final e in deckFxOn[deckIndex]) {
      mask |= 1 << e;
    }
    final d = deck(deckIndex);
    final heard = d.bpm > 1 ? d.bpm * d.rate : 120.0;
    if (deckFxOn[deckIndex].isEmpty && _afxBits[deckIndex] != 0) {
      // Auto FX owns this deck's effects: its own amount and length.
      final beat = 60 / heard;
      _engine.setDeckFx(deckIndex, _afxBits[deckIndex], _afxAmt[deckIndex], (_afxBits[deckIndex] & 1) != 0 ? beat * 0.5 : beat);
      return;
    }
    _engine.setDeckFx(deckIndex, mask, fxAmount, fxBeats * 60 / heard);
  }

  void setFx({int? type, double? amount, double? beats}) {
    if (type != null) fxType = type.clamp(0, 3);
    if (amount != null) fxAmount = amount.clamp(0.0, 1.0).toDouble();
    if (beats != null) fxBeats = beats;
    _applyFx();
    for (var i = 0; i < deckCount; i++) {
      if (deckFxOn[i].isNotEmpty) _applyDeckFx(i);
    }
    notifyListeners();
  }

  void _applyFx() {
    final sec = fxType == 3 ? fxBeats * 4 : fxBeats * 60 / _heardBpm();
    _engine.setFx(fxType, fxAmount, sec);
  }

  void setStripOn(bool on) {
    stripOn = on;
    notifyListeners();
  }

  void setMasterEq(int band, double db) {
    if (band < 0 || band >= eqBandCount) return;
    eqBands[band] = db.clamp(-12.0, 12.0).toDouble();
    _engine.setMasterEq(band, eqBands[band]);
    _saveMasterEq();
    notifyListeners();
  }

  void setMasterEqAll(List<double> db) {
    for (var b = 0; b < eqBandCount && b < db.length; b++) {
      eqBands[b] = db[b].clamp(-12.0, 12.0).toDouble();
      _engine.setMasterEq(b, eqBands[b]);
    }
    _saveMasterEq();
    notifyListeners();
  }

  static const _masterEqKey = 'eq_master_v1';

  /// The sound you left the equaliser on; "Warm" until you change it.
  Future<void> _loadMasterEq() async {
    var bands = eqPresets.firstWhere((p) => p.name == 'Warm').bands;
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(_masterEqKey);
      if (saved != null) bands = [for (final v in saved) double.parse(v)];
    } catch (_) {}
    setMasterEqAll(bands);
  }

  void _saveMasterEq() {
    SharedPreferences.getInstance()
        .then((p) => p.setStringList(_masterEqKey, [for (final v in eqBands) '$v']))
        .catchError((_) => false);
  }

  /// Presets you saved yourself (name -> 10 dB values).
  final Map<String, List<double>> customEq = {};

  Future<void> loadCustomEq() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString('eq_custom_presets');
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      customEq
        ..clear()
        ..addAll({for (final e in m.entries) e.key: [for (final v in e.value as List) (v as num).toDouble()]});
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveCustomEq() async {
    try {
      await (await SharedPreferences.getInstance()).setString('eq_custom_presets', jsonEncode(customEq));
    } catch (_) {}
    notifyListeners();
  }

  void saveEqPreset(String name) {
    customEq[name] = List<double>.of(eqBands);
    _saveCustomEq();
  }

  void deleteEqPreset(String name) {
    customEq.remove(name);
    _saveCustomEq();
  }

  void resetMasterEq() {
    for (var b = 0; b < eqBandCount; b++) {
      eqBands[b] = 0;
      _engine.setMasterEq(b, 0);
    }
    _saveMasterEq();
    notifyListeners();
  }

  /// Turn on while the equaliser screen is showing; off saves a little CPU.
  void setSpectrumOn(bool on) {
    spectrumOn = on;
    if (!on) {
      for (var i = 0; i < spectrumBandCount; i++) {
        spectrum[i] = 0;
        spectrumPeak[i] = 0;
      }
    }
  }

  void _updateSpectrum() {
    final raw = _engine.spectrum();
    for (var i = 0; i < spectrumBandCount; i++) {
      final amp = raw[i];
      final db = amp > 1e-6 ? 20 * math.log(amp) / math.ln10 : -120.0;
      final level = ((db + 54) / 48).clamp(0.0, 1.0).toDouble();
      // Rise fast, fall slowly, like an old analyser.
      spectrum[i] = level > spectrum[i] ? level : spectrum[i] * 0.82 + level * 0.18;
      if (spectrum[i] >= spectrumPeak[i]) {
        spectrumPeak[i] = spectrum[i];
        _peakHold[i] = 14; // about 0.7 s at 50 ms per tick
      } else if (_peakHold[i] > 0) {
        _peakHold[i]--;
      } else {
        spectrumPeak[i] = math.max(0.0, spectrumPeak[i] - 0.03);
      }
    }
  }

  DeckState deck(int i) {
    switch (i) {
      case 0:
        return deckA;
      case 1:
        return deckB;
      case 2:
        return deckC;
      default:
        return deckD;
    }
  }

  void clearError() {
    engineError = null;
    notifyListeners();
  }

  void _onUsbEvent(UsbHotplugEvent event) {
    if (event.attached) {
      _onUsbAttached(event);
    } else {
      _onUsbDetached(event);
    }
  }

  void _onUsbAttached(UsbHotplugEvent event) {
    if (externalMixer) return;
    if (_declinedMixerIds.contains(event.id)) return;
    if (mixerOffer?.id == event.id) return;
    mixerOffer = UsbMixerOffer(
      id: event.id,
      channels: event.channels,
      name: event.name,
    );
    notifyListeners();
  }

  void _onUsbDetached(UsbHotplugEvent event) {
    _declinedMixerIds.remove(event.id);
    final offeringThis = mixerOffer?.id == event.id;
    if (offeringThis) mixerOffer = null;
    if (externalMixer && usbDeviceId == event.id) {
      final name = UsbOutput.deviceLabel(
        usbDeviceName.isEmpty ? event.name : usbDeviceName,
      );
      setExternalMixer(false).then((_) {
        engineError = '$name disconnected; audio is back on the phone.';
        notifyListeners();
      });
      return;
    }
    if (offeringThis) notifyListeners();
  }

  Future<void> acceptMixerOffer() async {
    mixerOffer = null;
    notifyListeners();
    await setExternalMixer(true);
  }

  void declineMixerOffer() {
    final id = mixerOffer?.id;
    if (id != null) _declinedMixerIds.add(id);
    mixerOffer = null;
    notifyListeners();
  }

  void _tick() {
    if (fxType == 1) _applyFx(); // echo length follows the tempo
    for (var i = 0; i < deckCount; i++) {
      if (deckFxOn[i].isNotEmpty) _applyDeckFx(i);
    }
    var dirty = false;
    if (recording) {
      recordSeconds = _engine.recordSeconds();
      dirty = true;
    }
    // Dark mode still shows the bars, so the Booth keeps them moving; the other effects stay off.
    if (spectrumOn || (!ScreenBrightness.lowPower.value && (effectsOn || stripOn))) {
      _updateSpectrum();
      dirty = true;
    }
    for (var i = 0; i < deckCount; i++) {
      final d = deck(i);
      if (!d.loaded || !d.playing) continue;
      d.position = _engine.position(i);
      d.playing = _engine.isPlaying(i);
      if (d.loopEnabled) {
        _readLoop(i);
      }
      dirty = true;
    }
    if (_breakBassTick()) dirty = true;
    _afxBuildTick();
    if (_driftTick()) dirty = true;
    if (_automixTick()) dirty = true;
    if (dirty) notifyListeners();
    _soundWatch();
  }

  // ---- Phone calls and a sound output that has died -------------------------
  int _watchTicks = 0;
  int _lastCallbacks = -1;
  bool _heldForCall = false;

  /// Once a second or so: pause the set for a phone call and carry on after
  /// it; reopen the sound output if it stopped taking sound.
  void _soundWatch() {
    if (!Platform.isAndroid || ++_watchTicks < 30) return;
    _watchTicks = 0;
    final playing = [for (var i = 0; i < deckCount; i++) deck(i)].any((d) => d.loaded && d.playing);
    if (playing && !externalMixer) {
      final n = _engine.callbacks();
      if (n == _lastCallbacks) {
        DebugLog.add('audio', 'the sound output stopped: opening it again');
        _engine.ensureRunning(stalled: true);
      }
      _lastCallbacks = n;
    } else {
      _lastCallbacks = -1;
    }
    if (!_heldForCall && !(automixOn && !automixPaused)) return;
    const MethodChannel('sidedeck/audio').invokeMethod<bool>('inCall').then((call) {
      if (call == true && !_heldForCall && automixOn && !automixPaused) {
        automixPauseToggle();
        _heldForCall = true;
        DebugLog.add('audio', 'phone call: set paused');
      } else if (call != true && _heldForCall) {
        _heldForCall = false;
        _engine.ensureRunning();
        if (automixOn && automixPaused) automixPauseToggle();
      }
    }).catchError((_) {});
  }

  // ---- Decks 3 and 4 are hidden unless switched on in settings.
  bool showDecks34 = false;

  /// How many decks the screens offer.
  int get visibleDecks => showDecks34 ? 4 : 2;

  Future<void> loadDeckSetting() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      showDecks34 = prefs.getBool('show_decks_34') ?? false;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setShowDecks34(bool v) async {
    showDecks34 = v;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('show_decks_34', v);
    } catch (_) {}
  }

  /// Files that have been put on a deck, and files that would not load.
  final Set<String> loadedPaths = {};
  final Set<String> failedPaths = {};

  /// Paths of what plays next (the chosen next track first), for the screen.
  /// An ordered playlist (from the Library filters) played start to finish.
  List<String>? _plist;
  List<String>? get playlist => _plist;
  bool get playlistActive => _plist != null && automixOn;

  /// 1-based place of the playing track in the playlist (0 when not in it).
  int get playlistPos {
    final pl = _plist;
    if (pl == null || _automixIndex < 0 || _automixIndex >= _automixQueue.length) return 0;
    return pl.indexOf(_automixQueue[_automixIndex]) + 1;
  }

  /// Plays [paths] in this order, one after another, mixing each into the next.
  /// Nothing else is fetched or queued until it ends or is stopped.
  String? automixPlaylist(List<String> paths) {
    if (!automixOn) return 'Start a set first.';
    final list = [for (final p in paths) if (File(p).existsSync()) p];
    if (list.isEmpty) return 'None of those tracks are on the phone.';
    _plist = list;
    final upcoming = _automixIndex + 1 < _automixQueue.length ? _automixQueue.sublist(_automixIndex + 1) : const <String>[];
    for (final p in list) {
      final k = _trackKey(p);
      _userOk.add(p);
      _automixPlayed.remove(k);
      _recentPlayed.remove(k);
      _rejected.remove(p);
      if (!upcoming.contains(p)) _automixQueue.add(p);
    }
    _clearUpNext();
    DebugLog.add('automix', 'playlist: ${list.length} tracks in order');
    final msg = automixSkip(automixPlayingDeck, prefer: list.first);
    notifyListeners();
    return msg;
  }

  /// Takes a waiting track out of the queue (and the playlist). Returns false
  /// when it cannot be removed: it is the one being mixed in right now.
  bool automixRemove(String path) {
    if (_automixFading && _automixNextTarget >= 0 && _automixNextTarget < _automixQueue.length && _automixQueue[_automixNextTarget] == path) {
      return false;
    }
    _plist?.remove(path);
    _hidden.add(path);
    for (var i = _automixQueue.length - 1; i > _automixIndex; i--) {
      if (_automixQueue[i] == path) _automixQueue.removeAt(i);
    }
    if (_upNext == path) {
      _upNext = null;
      _automixPreloaded = false;
    }
    _flowNext = null;
    if (_forcePath == path) _forcePath = null;
    _fresh.remove(path);
    notifyListeners();
    return true;
  }

  void automixPlaylistStop() {
    if (_plist == null) return;
    _plist = null;
    DebugLog.add('automix', 'playlist stopped');
    notifyListeners();
  }

  List<String> get automixUpcoming {
    if (!automixOn) return const [];
    final out = <String>[];
    if (_upNext != null) out.add(_upNext!);
    final pl = _plist;
    if (pl != null) {
      final cur = _automixIndex >= 0 && _automixIndex < _automixQueue.length ? _automixQueue[_automixIndex] : null;
      for (final q in pl) {
        if (q != cur && !out.contains(q) && !_wasPlayed(q)) out.add(q);
      }
      return out;
    }
    for (var i = math.max(0, _automixIndex + 1); i < _automixQueue.length; i++) {
      final q = _automixQueue[i];
      if (!out.contains(q) && !_wasPlayed(q)) out.add(q);
    }
    return out;
  }

  /// Tracks queued after the one now playing in automix.
  int get automixWaiting =>
      automixOn ? math.max(0, _automixQueue.length - _automixIndex - 1) : 0;

  /// Called when nothing left in the queue fits the playing track (tempo or
  /// key); the app uses it to fetch a matching track from Soulseek.
  void Function(String artist, double bpm, CamelotKey? key, String title, String genre)? onNeedTrack;
  String? _needAsked;
  DateTime _needAskedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _needCheck = DateTime.fromMillisecondsSinceEpoch(0);

  void _checkNeedTrack() {
    if (_plist != null || macLeft) return; // Mac tracks first: no fetching while any are left
    final cb = onNeedTrack;
    if (cb == null || _automixIndex < 0 || _automixIndex >= _automixQueue.length) return;
    final now = DateTime.now();
    if (now.difference(_needCheck).inSeconds < 5) return;
    _needCheck = now;
    final path = _automixQueue[_automixIndex];
    if (_needAsked == path && now.difference(_needAskedAt).inSeconds < 20) return;
    final cur = _flowOf(path);
    if (cur == null) return;
    var fits = 0;
    for (var i = _automixIndex + 1; i < _automixQueue.length; i++) {
      final q = _automixQueue[i];
      if (_wasPlayed(q)) continue;
      final c = _flowOf(q);
      if (c == null) continue;
      if (_rejected.contains(q) || !_suits(q)) continue;
      if (cur.key != null && c.key != null && keyMatch(cur.key!, c.key!).score < 70) continue;
      fits++;
    }
    // With your own genres picked, a pinned download is wanted even when the
    // queue has other tracks that fit.
    final pinned = genrePinned?.call() ?? false;
    final fp = _forcePath;
    final waitingPinned = fp != null && !_wasPlayed(fp) && _automixQueue.contains(fp);
    // Always keep one fresh download on the way, even when the playlist still
    // has tracks that fit (when fetching is switched on).
    final wantFresh = fetchWanted?.call() ?? false;
    final waitingFresh = _fresh.any((f) => _automixQueue.contains(f) && !_wasPlayed(f) && !_rejected.contains(f));
    if (pinned ? waitingPinned : (wantFresh ? waitingFresh : fits > 0)) return;
    _needAsked = path;
    _needAskedAt = now;
    final name = path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final dash = name.indexOf(' - ');
    var artist = cur.artist;
    var title = dash > 0 ? name.substring(dash + 3).trim() : name;
    if (artist.isEmpty) {
      // No "Artist - Title" name: use what comes before a bracket, e.g.
      // "baby ford & zip (glidin' along)-[perl 061]" gives "baby ford & zip".
      final cut = RegExp(r'\s*[\(\[]|\s-').firstMatch(name);
      final head = (cut != null && cut.start > 1 ? name.substring(0, cut.start) : name)
          .replaceFirst(RegExp(r'^\d+[\.\s-]+'), '')
          .trim();
      artist = head;
      title = name;
    }
    DebugLog.add('automix', 'nothing in the queue fits $name (${cur.bpm.round()} BPM), asking Soulseek for a match');
    cb(artist, cur.bpm, cur.key, title, genreOf?.call(path) ?? '');
  }

  /// "More like this": look through the library (the automix list) for a
  /// track that fits this deck's track and play it next; if there is none,
  /// ask Soulseek for one like it. Returns what happened, for the screen.
  String automixMoreLike(int deckIndex) {
    if (!automixOn || _automixDeck < 0) return 'Start Auto DJ first.';
    if (_automixFading) {
      _setMoreLike('More like this: a mix is happening, press again in a moment.');
      return 'A mix is happening: press it again in a moment.';
    }
    final path = deck(deckIndex).path;
    if (path == null || path.isEmpty) return 'Load a track first.';
    final src = _flowOf(path);
    final srcGenre = genreOf?.call(path) ?? '';
    _setMoreLike('More like this: looking in your library…');
    final onDeck = <String>{
      for (var i = 0; i < 2; i++) if ((deck(i).path ?? '').isNotEmpty) _trackKey(deck(i).path!),
    };
    // Three passes, each looser than the last, so something is always picked
    // when the library has anything unplayed: same tempo + key + genre, then
    // tempo only, then simply the closest tempo.
    String? best;
    for (var pass = 0; pass < 3 && best == null; pass++) {
      var bestScore = -1e9;
      for (final q in _automixQueue) {
        final k = _trackKey(q);
        if (onDeck.contains(k) || _wasPlayed(q) || failedPaths.contains(q)) continue;
        if (Dislikes.instance.hasPath(q) || !File(q).existsSync()) continue;
        if (_avoided(q)) continue;
        final c = _flowOf(q);
        var score = 0.0;
        if (src != null && src.bpm > 0 && c != null && c.bpm > 0) {
          final gap = bpmGapPercent(src.bpm, c.bpm).abs();
          if (pass < 2 && gap > (pass == 0 ? 6 : 9)) continue;
          score -= gap * 4;
          if (pass == 0 && src.key != null && c.key != null) {
            final km = keyMatch(src.key!, c.key!).score;
            if (km < 50) continue;
            score += km * 0.3;
          }
        } else {
          if (pass == 0) continue;
          score -= 60; // tempo not known: after every known fit
        }
        final g = genreOf?.call(q) ?? '';
        if (srcGenre.isNotEmpty && g.isNotEmpty) {
          if (genresSimilar(srcGenre, g)) {
            score += 15;
          } else if (pass == 0) {
            continue;
          }
        }
        if (score > bestScore) {
          bestScore = score;
          best = q;
        }
      }
    }
    String shown(String f) =>
        f.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final cb = onNeedTrack;
    final canAsk = cb != null && (fetchWanted?.call() ?? true);
    String msg;
    if (best != null) {
      _forcePath = best;
      _upNext = best;
      _automixPreloaded = false;
      _rejected.remove(best);
      _flowNext = null;
      _mixNow = true; // straight away
      automixStatus = 'More like this: mixing in ${shown(best)}';
      DebugLog.add('automix', 'more like this: library pick ${shown(best)}');
      msg = 'Mixing in ${shown(best)} from your library'
          '${canAsk ? '. Asking Soulseek for a better match too.' : '.'}';
      _setMoreLike(canAsk
          ? 'Mixing in ${shown(best)} (library). Asking Soulseek for a better match; it switches if one arrives.'
          : 'Mixing in ${shown(best)} (library).');
    } else {
      msg = canAsk
          ? 'Nothing unplayed in the library. Asking Soulseek: it plays next when it arrives.'
          : 'Nothing unplayed in the library, and Soulseek fetching is off.';
      _setMoreLike(canAsk ? 'Asking Soulseek for something like this…' : msg);
    }
    if (canAsk) {
      final name = shown(path);
      final dash = name.indexOf(' - ');
      var artist = src?.artist ?? '';
      var title = dash > 0 ? name.substring(dash + 3).trim() : name;
      if (artist.isEmpty) {
        final cut = RegExp(r'\s*[\(\[]|\s-').firstMatch(name);
        artist = (cut != null && cut.start > 1 ? name.substring(0, cut.start) : name)
            .replaceFirst(RegExp(r'^\d+[\.\s-]+'), '')
            .trim();
        title = name;
      }
      armPlayNext();
      _moreLikeArmed = true;
      DebugLog.add('automix', 'more like this: asking Soulseek like $name');
      cb(artist, src?.bpm ?? 0, src?.key, title, srcGenre);
    }
    notifyListeners();
    return msg;
  }

  /// What the More like this button is doing, shown on the decks for a while.
  String? moreLikeStatus;
  bool _moreLikeArmed = false;
  Timer? _moreLikeTimer;

  void _setMoreLike(String text, {int seconds = 40}) {
    moreLikeStatus = text;
    _moreLikeTimer?.cancel();
    _moreLikeTimer = Timer(Duration(seconds: seconds), () {
      moreLikeStatus = null;
      _moreLikeArmed = false;
      notifyListeners();
    });
    notifyListeners();
  }

  /// A new track (for example a finished Soulseek download) joins the end of
  /// the automix queue if automix is running.
  void automixAppend(String path) {
    if (!automixOn || _plist != null || _automixQueue.contains(path)) return;
    if (_automixQueue.any((q) => _trackKey(q) == _trackKey(path))) return;
    _automixQueue.add(path);
    _learnAfterAnalysis(path);
    // A genre you chose yourself: this download plays next.
    final armed = _playNextArmed &&
        DateTime.now().difference(_playNextAt).inMinutes < 10 &&
        !_automixFading;
    if (armed) {
      _playNextArmed = false;
      if (_askedArmed) _userOk.add(path);
      _askedArmed = false;
      _forcePath = path;
      _mixNow = true;
      _upNext = path;
      _automixPreloaded = false;
      _rejected.remove(path);
      DebugLog.add('automix', 'your genre choice arrived, playing it next: ${path.split(RegExp(r'[\\/]')).last}');
      if (_moreLikeArmed) {
        _moreLikeArmed = false;
        _setMoreLike('Soulseek found ${path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '')}: switching to it.', seconds: 12);
      }
    } else if (_moreLikeArmed && _automixFading) {
      _moreLikeArmed = false;
      _setMoreLike('Soulseek found one: it plays after this mix.', seconds: 12);
    }
    // A fresh download plays before the playlist's own tracks (the genre and
    // tempo checks still apply when it loads).
    _fresh.add(path);
    if (!armed && !_automixFading && _upNext != path) {
      _upNext = path;
      _automixPreloaded = false;
      _rejected.remove(path);
    }
    notifyListeners();
  }

  /// Downloads made for automix (not from the playlist you started with).
  final Set<String> _fresh = {};

  bool _playNextArmed = false;

  /// Wanted intensity 0..3 (see AutoFetch.intensity).
  int Function()? intensityWanted;

  /// True when automix should bring in new downloads all the time.
  bool Function()? fetchWanted;

  /// Genres picked by the user are in force: fetch them, skip the genre gate.
  bool Function()? genrePinned;

  /// The tempo range picked with the genres (null when none is in force).
  (double, double)? Function()? tempoWindow;

  /// The playback rate that lands [bpm] inside the picked range: 1.0 when it
  /// is already inside, the nearest edge within 8 %, null when out of reach.
  double? _winFit(double bpm) {
    final w = tempoWindow?.call();
    if (w == null || bpm <= 1) return 1.0;
    final lo = w.$1, hi = w.$2;
    if (bpm >= lo && bpm <= hi) return 1.0;
    final r = bpm < lo ? (lo + 0.5) / bpm : (hi - 0.5) / bpm;
    return (r >= 0.92 && r <= 1.08) ? r : null;
  }

  /// The decades picked in the start panel, as years (from, to), or null.
  (int, int)? decadeRange;
  int Function(String path)? yearOf;

  /// Band music and electronic music are kept apart unless this says both may
  /// mix (off by default). [bandsMode] says which side is wanted.
  bool Function()? allowBothKinds;
  bool Function()? bandsMode;

  /// When true, a track whose genre is unknown is treated as the wrong kind
  /// (so an untagged band track never slips into an electronic set).
  bool Function()? rejectUnknownKind;

  /// True for a track that came from a request, import, screenshot or link.
  bool Function(String path)? requestedPath;

  /// A track you asked for by name (not just one in your own folder).
  bool Function(String path)? askedByName;

  /// Unknown-genre tracks the user pressed in the waiting queue.
  final Set<String> _userOk = {};

  bool get _kindStrict => !(allowBothKinds?.call() ?? false);

  /// False for a track of the other kind. Unknown or pop-like genres pass.
  /// 0 any, 1 vocals, 2 instrumental.
  int Function()? vocalMode;

  /// Mood by musical key: 0 whatever, 1 sad (minor keys), 2 moody (mostly
  /// minor), 3 bright (mostly major), 4 happy (major keys).
  int Function()? moodMode;

  bool _kindOk(String path) {
    // Only the genres you picked, unless you chose or asked for this track.
    final pg = pickedGenres?.call() ?? const <String>[];
    if (pg.isNotEmpty &&
        !_userOk.contains(path) &&
        !(askedByName?.call(path) ?? false) &&
        !isPickedGenre(genreOf?.call(path) ?? '', pg)) {
      return false;
    }
    final vm = vocalMode?.call() ?? 0;
    if (vm != 0 &&
        !_userOk.contains(path) &&
        !(requestedPath?.call(path) ?? false) &&
        vocalClash(path.split(RegExp(r'[\\/]')).last, vm)) {
      return false;
    }
    final mm = moodMode?.call() ?? 0;
    if (mm != 0 && !_userOk.contains(path) && !(requestedPath?.call(path) ?? false)) {
      final k = _flowOf(path)?.key;
      if (k != null) {
        final wantMinor = mm <= 2;
        final off = k.minor != wantMinor;
        // Moody / bright let a quarter of the off-mood tracks through (a stable pick per track).
        if (off && (mm == 1 || mm == 4 || path.hashCode.abs() % 4 != 0)) return false;
      }
    }
    if (!_kindStrict) return true;
    final fam = genreFamily(genreOf?.call(path) ?? '');
    if (fam == null) {
      return !(rejectUnknownKind?.call() ?? false) || _userOk.contains(path) || (requestedPath?.call(path) ?? false);
    }
    if (fam == 'pop') return true;
    final bands = bandsMode?.call() ?? false;
    return bands ? fam == 'bands' : fam != 'bands';
  }

  /// True when [path] passes the genre, vocal, mood, year and tempo rules.
  bool automixFits(String path) => _inWindow(path);

  /// The genres picked on the front page. A track tagged with another genre
  /// is not chosen (untagged tracks and ones you chose by hand still are).
  List<String> Function()? pickedGenres;

  bool _desperate = false;

  bool _inWindow(String path) {
    if (_hidden.contains(path)) return false;
    if (MacSync.instance.down && MacSync.instance.isStub(path)) return false; // the Mac is not answering
    if (!_kindOk(path)) return false;
    if (_desperate) return true; // last resort: tempo window and genres are dropped
    final dr = decadeRange;
    if (dr != null) {
      final y = yearOf?.call(path) ?? 0;
      if (y > 0 && (y < dr.$1 || y > dr.$2)) return false; // unknown years pass
    }
    final c = _flowOf(path);
    if (c == null || c.bpm <= 1) return true; // unknown: checked once it is loaded
    return _winFit(c.bpm) != null;
  }
  bool _mixNow = false;
  DateTime? _skipAt;

  /// Skip: on the playing deck, mix into the next track now; on the waiting
  /// deck, drop that track and choose another.
  /// Tracks you took out of the queue: they are not chosen again.
  final Set<String> _hidden = {};

  /// Makes a track you picked by hand playable next: not held back by the
  /// played, tempo, genre or tried-and-turned-down rules, and in the queue.
  void _userPick(String path) {
    final k = _trackKey(path);
    _hidden.remove(path);
    _userOk.add(path);
    _rejected.remove(path);
    failedPaths.remove(path);
    _automixPlayed.remove(k);
    _recentPlayed.remove(k);
    if (!_automixQueue.contains(path)) _automixQueue.add(path);
  }

  double? _userBlend;
  String? automixSkip(int deckIndex, {String? prefer, double? blend}) {
    if (blend != null) _userBlend = blend;
    if (prefer != null) {
      _userPick(prefer);
    }
    if (!automixOn || _automixDeck < 0) return 'Automix is not running.';
    if (_automixFading) {
      // Skip during a mix: never chop it. Let it finish, then blend straight
      // into the next track.
      _pendingSkip = true;
      _pendingPrefer = prefer;
      DebugLog.add('automix', 'skip during a mix: the next blend starts as soon as this one is done');
      automixStatus = 'Next track blends in right after this mix';
      notifyListeners();
      return null;
    }
    final playingDeck = deck(_automixDeck);
    final heard = playingDeck.bpm > 1 ? playingDeck.bpm * playingDeck.rate : 0.0;
    final pressed = deck(deckIndex).path;
    final onPlaying = deckIndex == _automixDeck;
    // The replacement: the unplayed library track with the closest tempo to
    // what is playing now (key and genre break ties).
    final keep = onPlaying ? _upNext : null;
    String? best;
    if (prefer != null && File(prefer).existsSync()) {
      best = prefer; // the one you pressed in the queue
    } else if (keep != null && File(keep).existsSync() && !_rejected.contains(keep)) {
      best = keep; // a track is ready and waiting: that is the one to play
    } else {
      best = _closestTempoPick(heard, exclude: {if (pressed != null) pressed});
    }
    if (best == null) {
      for (final u in automixUpcoming) {
        if (u != pressed && File(u).existsSync() && !failedPaths.contains(u) && _kindOk(u)) {
          best = u;
          break;
        }
      }
    }
    if (pressed != null && !onPlaying) {
      _markPlayed(pressed);
    }
    if (best == null) {
      DebugLog.add('automix', 'skip: nothing unplayed in the library, asking Soulseek');
      if (onPlaying) {
        _skipAt = DateTime.now();
      } else {
        _clearUpNext();
        if (pressed != null) _rejected.add(pressed);
      }
      _loadHold = DateTime(2000);
      automixStatus = 'Skipped: nothing in the library, getting one from Soulseek…';
      _setMoreLike('Skip: nothing unplayed in the library, asking Soulseek for one.', seconds: 20);
      _askForTrackNow();
      notifyListeners();
      return null;
    }
    final name = best.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    DebugLog.add('automix', 'skip: ${onPlaying ? 'mixing into' : 'loading on deck ${deckIndex + 1}'} $name');
    if (prefer != null && best == prefer) {
      _forcePath = best;
      _forceAnyTempo = true;
    }
    if (best != keep) {
      _clearUpNext(); // (this also empties the turned-down list)
      if (pressed != null && !onPlaying) _rejected.add(pressed);
      _forcePath = best;
      _forceAnyTempo = true;
      _upNext = best;
      _automixPreloaded = false;
      _flowNext = null;
      _rejected.remove(best);
    }
    _loadHold = DateTime(2000);
    if (onPlaying) _skipAt = DateTime.now();
    automixStatus = 'Skipped: $name';
    _setMoreLike('Skip: ${onPlaying ? 'mixing in' : 'loading'} $name', seconds: 15);
    notifyListeners();
    return null;
  }

  bool _forceAnyTempo = false;
  bool _quickNext = false;

  // ---- Manual blend: you move the crossfader, the EQ follows ---------------
  bool _manualStart = false;
  bool _deferManual = false;
  String? _deferPrefer;
  bool _manualMix = false;
  double _manualT = 0;
  DateTime _manualTouch = DateTime.now();
  DateTime _manualAsked = DateTime.now();

  /// True while a manual blend is waiting to begin or in progress.
  bool get manualPending => _manualStart;
  bool get manualMixing => _manualMix && _automixFading;
  double get manualT => _manualT;

  /// How far through the blend we are (0 to 1) while any mix is running.
  double _fadeProgress = 0;
  bool get blending => _automixFading;
  double get blendProgress => _manualMix ? _manualT : _fadeProgress;

  /// Take over an automatic blend from where it is.
  void takeBlend(double v) {
    if (!_automixFading) return;
    _manualMix = true;
    setManualT(v);
  }

  /// The pause button by the blend: the mix stays at its level, both tracks
  /// still playing, until it is pressed again.
  bool _blendHold = false;
  bool get blendHeld => _blendHold && _automixFading;

  void toggleBlendHold() {
    if (!_automixFading) return;
    if (_blendHold) {
      // Carry on by itself from where it is.
      _automixFadeStart = DateTime.now().subtract(Duration(milliseconds: (_manualT * _fadeLen * 1000).round()));
      _manualMix = false;
    } else {
      takeBlend(blendProgress);
    }
    _blendHold = !_blendHold;
    notifyListeners();
  }

  /// Bring the next track in now and let the slider drive the blend.
  bool manualMixStart({String? prefer}) {
    if (!automixOn || _automixDeck < 0) return false;
    if (_automixFading) {
      // A mix is running: cue this one and start its hand blend as soon as that mix ends.
      _deferManual = true;
      _deferPrefer = prefer;
      return true;
    }
    if (prefer != null && File(prefer).existsSync()) {
      // The track you chose goes on the other deck now, then the slider blends it in.
      _userPick(prefer);
      _forcePath = prefer;
      _forceAnyTempo = true;
      if (_upNext != prefer) {
        _clearUpNext();
        _forcePath = prefer;
        _forceAnyTempo = true;
        _upNext = prefer;
        _automixPreloaded = false;
        _flowNext = null;
        _rejected.remove(prefer);
      }
      _loadHold = DateTime(2000);
      _userOk.add(prefer);
    }
    if (prefer == null && _upNext == null && automixUpcoming.isEmpty) {
      // Nothing downloaded yet: use the library track closest in tempo.
      final pd = deck(_automixDeck);
      final heard = pd.bpm > 1 ? pd.bpm * pd.rate : 0.0;
      final best = _closestTempoPick(heard, exclude: {if (pd.path != null) pd.path!});
      if (best != null && File(best).existsSync()) {
        _clearUpNext();
        _forcePath = best;
        _forceAnyTempo = true;
        _upNext = best;
        _automixPreloaded = false;
        _flowNext = null;
        _rejected.remove(best);
        _loadHold = DateTime(2000);
      }
    }
    _manualStart = true;
    _manualAsked = DateTime.now();
    return true;
  }

  void setManualT(double v) {
    _manualT = v.clamp(0.0, 1.0).toDouble();
    _manualTouch = DateTime.now();
  }
  bool _pendingSkip = false;
  String? _pendingPrefer;

  /// Replaces the playing track at once with [path] (a short 3 s hand-over,
  /// or an instant cut if a mix is already running).
  String? automixReplaceNow(String path) {
    _quickNext = true;
    _userOk.add(path);
    return automixSkip(automixPlayingDeck, prefer: path);
  }

  bool _isLoadedNext(String path) => _automixPreloaded && _upNext == path;

  /// Tempo gap in % between a heard tempo and a track's own tempo (999 when
  /// either is unknown).
  double _tempoGap(double heard, String path) {
    final c = _flowOf(path);
    if (heard <= 1 || c == null || c.bpm <= 1) return 999;
    return bpmGapPercent(heard, c.bpm).abs();
  }

  /// The unplayed track in the queue whose tempo is closest to [heard]; a
  /// track of unknown tempo only when nothing known is left.
  String? _closestTempoPick(double heard, {Set<String> exclude = const {}}) {
    final onDeck = <String>{
      for (var i = 0; i < 2; i++) if ((deck(i).path ?? '').isNotEmpty) _trackKey(deck(i).path!),
    };
    final ex = {for (final e in exclude) _trackKey(e)};
    final ref = _automixIndex >= 0 && _automixIndex < _automixQueue.length ? _flowOf(_automixQueue[_automixIndex]) : null;
    String? best;
    var bestScore = 1e18;
    for (var pass = 0; pass < 2 && best == null; pass++) {
      for (final q in _automixQueue) {
        final k = _trackKey(q);
        if (onDeck.contains(k) || ex.contains(k) || _wasPlayed(q) || failedPaths.contains(q)) continue;
        if (Dislikes.instance.hasPath(q) || !File(q).existsSync() || _avoided(q)) continue;
        if (!_inWindow(q)) continue;
        if (pass == 0 && _rejected.contains(q)) continue;
        final gap = _tempoGap(heard, q);
        var score = gap;
        final c = _flowOf(q);
        if (ref?.key != null && c?.key != null) {
          score -= keyMatch(ref!.key!, c!.key!).score / 100.0;
        }
        if (score < bestScore) {
          bestScore = score;
          best = q;
        }
      }
    }
    return best;
  }

  /// After a skip, look for a track at once (queue first, then Soulseek)
  /// instead of waiting out the usual pauses between asks.
  void _askForTrackNow() {
    _needCheck = DateTime.fromMillisecondsSinceEpoch(0);
    _needAsked = null;
    _checkNeedTrack();
  }

  DateTime _playNextAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _forcePath;

  /// The next download is one you asked for: it goes to the front.
  bool _askedArmed = false; // the download awaited is one you asked for
  void armPlayNext({bool asked = false}) {
    _askedArmed = asked;
    _playNextArmed = true;
    _playNextAt = DateTime.now();
  }

  /// A new download is analysed a little after it arrives; look again until
  /// its tempo and key are known so it can be matched.
  Future<void> _learnAfterAnalysis(String path) async {
    for (var i = 0; i < 15; i++) {
      _flowInfo.remove(path);
      await _flowLearn(path);
      if ((_flowInfo[path]?.bpm ?? 0) > 0) break;
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!automixOn) return;
    }
    notifyListeners();
  }

  // ---- Automix -----------------------------------------------------------
  // Plays a list of tracks one after another. Shortly before the playing deck
  // ends, the next track is loaded on the other deck, matched to the same
  // tempo, started on the same point in the beat, and crossfaded in.

  bool automixOn = false;
  /// How long before the end the mix starts (and how long it lasts).
  double automixFadeSeconds = 20;
  TransitionStyle automixStyle = TransitionStyle.auto;
  TransitionPlan? _plan;
  double _fadeLen = 20;

  /// How far into the next track it starts playing, rounded to whole bars.
  double automixStartOffset = 10;

  /// Seconds a track must play before automix may end it early at a quiet
  /// spot; 0 = always play tracks to their normal mix point.
  double earlyEndAfter = 0;

  /// Mix timing while automix runs: [fade] = seconds the blend lasts (starts
  /// that long before the end), [startOffset] = seconds into the next track.
  /// How long the blend itself lasts, set by the user; 0 = automatic (the
  /// "mix out" length decides).
  double automixBlendSeconds = 0;

  /// Seconds before the end that a mix must begin: the longer of the mix-out
  /// setting and a chosen blend length (it has to finish by the end).
  double get _lead => automixBlendSeconds > 0 ? math.max(automixFadeSeconds, automixBlendSeconds) : automixFadeSeconds;

  void setMixTiming({required double fade, required double startOffset, required double earlyAfter, double blend = 0}) {
    automixBlendSeconds = blend.clamp(0.0, 120.0).toDouble();
    automixFadeSeconds = fade.clamp(4.0, 90.0).toDouble();
    _baseFade = automixFadeSeconds;
    automixStartOffset = startOffset.clamp(0.0, 90.0).toDouble();
    earlyEndAfter = earlyAfter;
    // A plan made with the old settings is dropped, so the change counts from
    // the next decision on (a mix already running is left alone).
    if (!_automixFading) _plan = null;
    notifyListeners();
  }
  String? automixStatus;
  List<String> _automixQueue = [];
  int _automixIndex = -1; // queue index of the track on the current deck
  int _automixDeck = -1; // deck playing that track
  int _automixNextTarget = -1;
  bool _automixBusy = false;
  bool _automixPreloaded = false;
  bool _automixFading = false;
  DateTime _automixFadeStart = DateTime.fromMillisecondsSinceEpoch(0);
  double _automixFadeFrom = 0;

  // Tracks already played this run, by a name that ignores copies such as
  // "Song (1)", so the same track is never mixed in twice.
  final Set<String> _automixPlayed = {};

  // Tracks automix has played in the last 24 hours, kept across restarts, so
  // the same track is not mixed in again the same day.
  final Map<String, int> _recentPlayed = {};
  bool _recentLoaded = false;
  static const _recentHours = 24;

  Future<void> _loadRecent() async {
    if (_recentLoaded) return;
    _recentLoaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      for (final e in p.getStringList('automix_recent') ?? const <String>[]) {
        final i = e.lastIndexOf('|');
        if (i <= 0) continue;
        final t = int.tryParse(e.substring(i + 1));
        if (t != null) _recentPlayed[e.substring(0, i)] = t;
      }
    } catch (_) {}
    _pruneRecent();
  }

  void _pruneRecent() {
    final cutoff = DateTime.now().millisecondsSinceEpoch - _recentHours * 3600 * 1000;
    _recentPlayed.removeWhere((_, t) => t < cutoff);
  }

  bool _wasPlayed(String path) {
    if (Dislikes.instance.hasPath(path)) return true; // deleted = not liked
    final k = _trackKey(path);
    if (_automixPlayed.contains(k)) return true;
    if (_replayOk.contains(k)) return false; // replayed on purpose, nothing newer
    final t = _recentPlayed[k];
    return t != null &&
        DateTime.now().millisecondsSinceEpoch - t < _recentHours * 3600 * 1000;
  }

  void _markPlayed(String path) {
    _countPlay(path);
    final k = _trackKey(path);
    _automixPlayed.add(k);
    _recentPlayed[k] = DateTime.now().millisecondsSinceEpoch;
    _pruneRecent();
    SharedPreferences.getInstance().then((p) {
      p.setStringList('automix_recent',
          [for (final e in _recentPlayed.entries) '${e.key}|${e.value}']);
    }).catchError((_) {});
  }

  /// Loads the saved play history so screens can show what was played today.
  Future<void> loadPlayedHistory() async {
    await _loadRecent();
    await loadPlayCounts();
    notifyListeners();
  }

  bool playedRecently(String path) => _wasPlayed(path);

  /// Lets a library track through the genre filter (it was chosen on purpose).
  void automixAllow(String path) {
    _userOk.add(path);
    _hidden.remove(path);
  }

  /// A track you asked for that is already on the phone: it plays next, even
  /// if it played earlier.
  void automixPlayNextOwned(String path) {
    if (!automixOn || _plist != null) return;
    final k = _trackKey(path);
    _automixPlayed.remove(k);
    _recentPlayed.remove(k);
    automixAllow(path);
    for (var i = _automixQueue.length - 1; i > _automixIndex; i--) {
      if (_trackKey(_automixQueue[i]) == k) _automixQueue.removeAt(i);
    }
    _automixQueue.add(path);
    _playNextArmed = false;
    _forcePath = path;
    _upNext = path;
    _rejected.remove(path);
    _fresh.add(path);
    if (!_automixFading) {
      _mixNow = true;
      _automixPreloaded = false;
    }
    notifyListeners();
  }

  /// Plays any library track now (even one played earlier), mixing it in.
  String? automixPlayTrack(String path) {
    if (!automixOn) return 'Start a set first.';
    final k = _trackKey(path);
    _automixPlayed.remove(k);
    _recentPlayed.remove(k);
    final upcoming = _automixIndex + 1 < _automixQueue.length ? _automixQueue.sublist(_automixIndex + 1) : const <String>[];
    if (!upcoming.contains(path)) _automixQueue.add(path);
    return automixSkip(automixPlayingDeck, prefer: path);
  }

  // Tracks left out of the queue because they played in the last 24 hours.
  // Used only as a last resort so the music never stops.
  final List<String> _replayPool = [];
  final Set<String> _replayOk = {};

  /// How far a track's tempo is from the playing one, in 4 % steps (unknown
  /// tempo counts as far, so known close tracks win).
  int _tempoBucket(String path) {
    final curPath = _automixIndex >= 0 && _automixIndex < _automixQueue.length
        ? _automixQueue[_automixIndex]
        : null;
    final cur = curPath == null ? null : _flowOf(curPath);
    final c = _flowOf(path);
    if (cur == null || c == null || cur.bpm <= 1 || c.bpm <= 1) return 50;
    return (bpmGapPercent(cur.bpm, c.bpm).abs() / 4).floor();
  }

  /// The playing track is about to end (or has ended) and the usual picks all
  /// said no: take any track that is ready and unplayed, whatever its tempo or
  /// genre, so the music does not stop while a track is waiting. Only the hard
  /// rules stay: deleted/disliked/failed files, and bands versus electronic.
  int? _pickAnyReady() {
    final curPath = _automixIndex >= 0 && _automixIndex < _automixQueue.length ? _automixQueue[_automixIndex] : null;
    final cur = curPath == null ? null : _flowOf(curPath);
    int? best;
    var bestScore = -1e9;
    for (var i = _automixIndex + 1; i < _automixQueue.length; i++) {
      final path = _automixQueue[i];
      if (_wasPlayed(path) || failedPaths.contains(path) || Dislikes.instance.hasPath(path)) continue;
      if (!File(path).existsSync() || !_kindOk(path)) continue;
      if (!Avoids.instance.isEmpty && _avoided(path)) continue;
      // Off your choice: only if nothing else could ever play.
      if (!_fitsByLibrary(path) && _anotherFits(path)) continue;
      final c = _flowOf(path);
      var score = 0.0;
      if (cur != null && c != null && cur.bpm > 0 && c.bpm > 0) score -= bpmGapPercent(cur.bpm, c.bpm).abs();
      if (score > bestScore) {
        bestScore = score;
        best = i;
      }
    }
    if (best != null) {
      _upNext = _automixQueue[best];
      _automixPreloaded = false;
      _forceAnyTempo = true;
      DebugLog.add('automix', 'nothing fits well, but a track is ready: playing it so the music does not stop (${_automixQueue[best].split(RegExp(r'[\\/]')).last})');
    }
    return best;
  }

  int? _replayPick() {
    while (_replayPool.isNotEmpty) {
      // Ones that fit your choice come before any that do not.
      final off = [for (final p in _replayPool) if (!_fitsByLibrary(p)) p];
      if (off.length < _replayPool.length) _replayPool.removeWhere(off.contains);
      // Oldest-heard first, so the same few tracks never ping-pong. Tempo only
      // chooses among the longest-ago third.
      _replayPool.sort((a, b) =>
          (_recentPlayed[_trackKey(a)] ?? 0).compareTo(_recentPlayed[_trackKey(b)] ?? 0));
      final n = (_replayPool.length / 3).ceil().clamp(1, _replayPool.length);
      var bi = 0;
      for (var i = 1; i < n; i++) {
        if (_tempoBucket(_replayPool[i]) < _tempoBucket(_replayPool[bi])) bi = i;
      }
      _replayPool.insert(0, _replayPool.removeAt(bi));
      final path = _replayPool.removeAt(0);
      if (!File(path).existsSync() || Dislikes.instance.hasPath(path) || !_inWindow(path)) continue;
      if (_automixQueue.any((q) => _trackKey(q) == _trackKey(path))) continue;
      _replayOk.add(_trackKey(path));
      _automixQueue.add(path);
      _learnAfterAnalysis(path);
      DebugLog.add('automix', 'nothing new yet: replaying the track played longest ago: ${path.split(RegExp(r'[\\/]')).last}');
      return _automixQueue.length - 1;
    }
    return null;
  }

  /// The very last resort so the music never stops: every track still in the
  /// queue is playable again, the one heard longest ago first (never one on a
  /// deck, a deleted file or a disliked track).
  DateTime _lastResortAt = DateTime(2000);

  int? _lastResortPick() {
    // Once per few seconds: it used to run every tick and flood the queue
    // with copies of one track, which froze the screen.
    final now = DateTime.now();
    if (now.difference(_lastResortAt).inSeconds < 8) return null;
    _lastResortAt = now;
    final onDeck = <String>{
      for (var i = 0; i < 2; i++) if ((deck(i).path ?? '').isNotEmpty) _trackKey(deck(i).path!),
    };
    final cands = <String>[];
    for (final q in _automixQueue) {
      final k = _trackKey(q);
      if (onDeck.contains(k) || Dislikes.instance.hasPath(q) || failedPaths.contains(q)) continue;
      if (!File(q).existsSync() || !_inWindow(q)) continue;
      if (cands.any((c) => _trackKey(c) == k)) continue;
      cands.add(q);
    }
    // Oldest-heard first; tempo only picks among the longest-ago third, so the
    // same two or three tracks can't keep coming back.
    cands.sort((a, b) =>
        (_recentPlayed[_trackKey(a)] ?? 0).compareTo(_recentPlayed[_trackKey(b)] ?? 0));
    String? best;
    if (cands.isNotEmpty) {
      final n = (cands.length / 3).ceil().clamp(1, cands.length);
      best = cands[0];
      for (var i = 1; i < n; i++) {
        if (_tempoBucket(cands[i]) < _tempoBucket(best!)) best = cands[i];
      }
    }
    if (best == null) return null;
    final k = _trackKey(best);
    if (_automixQueue.where((q) => _trackKey(q) == k).length > 1) return null;
    _automixPlayed.remove(k);
    _replayOk.add(k);
    _rejected.remove(best);
    _automixQueue.add(best);
    DebugLog.add('automix', 'queue used up and nothing new yet: playing again ${best.split(RegExp(r'[\\/]')).last}');
    return _automixQueue.length - 1;
  }

  // ---- Play counts (for the "Most played" sort) ----------------------------
  final Map<String, int> _plays = {};
  final Map<String, int> _playCountedAt = {};
  bool _playsLoaded = false;

  int playCountOf(String path) => _plays[_trackKey(path)] ?? 0;

  Future<void> loadPlayCounts() async {
    if (_playsLoaded) return;
    _playsLoaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      for (final e in p.getStringList('play_counts_v1') ?? const <String>[]) {
        final i = e.lastIndexOf('|');
        final n = i > 0 ? int.tryParse(e.substring(i + 1)) : null;
        if (n != null) _plays[e.substring(0, i)] = n;
      }
    } catch (_) {}
  }

  /// One more play for a track (not counted again within ten minutes, so
  /// pausing and resuming does not add up).
  void _countPlay(String path) {
    final k = _trackKey(path);
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _playCountedAt[k];
    if (last != null && now - last < 10 * 60 * 1000) return;
    _playCountedAt[k] = now;
    _plays[k] = (_plays[k] ?? 0) + 1;
    SharedPreferences.getInstance().then((p) {
      p.setStringList('play_counts_v1', [for (final e in _plays.entries) '${e.key}|${e.value}']);
    }).catchError((_) {});
  }

  /// The DJ deleted this track: take it out of the automix queue if it has
  /// not played yet.
  void automixDrop(String path) {
    if (!automixOn) return;
    final k = _trackKey(path);
    for (var i = _automixQueue.length - 1; i > _automixIndex; i--) {
      if (_trackKey(_automixQueue[i]) == k) {
        _automixQueue.removeAt(i);
        if (_flowNext == i) _flowNext = null;
      }
    }
    notifyListeners();
  }

  /// Takes the track off a deck for good: it is marked as disliked, dropped
  /// from the automix queue and unloaded. Returns a message when it cannot
  /// be done right now, otherwise null. If automix was playing that deck, the
  /// other deck carries on.
  String? removeFromDeck(int i) {
    final d = deck(i);
    if (!d.loaded) return 'Nothing is loaded on deck ${i + 1}.';
    if (automixOn && _automixFading) return 'Wait for the mix to finish, then remove it.';
    if (automixOn && _automixBusy) return 'Automix is loading a track. Try again in a moment.';
    final path = d.path ?? '';
    final wasCurrent = automixOn && i == _automixDeck;
    final wasNext = automixOn && _automixDeck >= 0 && i == 1 - _automixDeck;
    _engine.play(i, false);
    d.playing = false;
    _engine.unload(i);
    d.loaded = false;
    d.title = 'Empty';
    d.artist = '';
    d.path = null;
    d.position = 0;
    d.duration = 0;
    d.bpm = 0;
    d.key = -1;
    loadedPaths.remove(path);
    automixDrop(path);
    if (wasNext) {
      _upNext = null;
      _automixPreloaded = false;
    }
    if (wasCurrent) {
      // Same as a deck that ended: bring in the next suitable track.
      _automixDeckEnded(i, 1 - i);
    }
    notifyListeners();
    return null;
  }

  /// Forget what was played in the last 24 hours.
  Future<void> clearPlayedHistory() async {
    _recentPlayed.clear();
    _automixPlayed.clear();
    try {
      (await SharedPreferences.getInstance()).remove('automix_recent');
    } catch (_) {}
    notifyListeners();
  }

  static String _trackKey(String path) {
    var name = path.split(RegExp(r'[\\/]')).last;
    name = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    name = name.replaceFirst(RegExp(r'\s*\(\d+\)$'), '');
    return name.toLowerCase().trim();
  }

  // ---- Set flow ----------------------------------------------------------
  SetFlow? _flow;

  /// Applies timing and set-order changes while automix is already running.
  Future<void> automixLive({
    required double fadeSeconds,
    required double startOffsetSeconds,
    required FlowArc arc,
    required double lengthMinutes,
  }) async {
    automixFadeSeconds = fadeSeconds.clamp(4.0, 180.0).toDouble();
    _baseFade = automixFadeSeconds;
    automixStartOffset = startOffsetSeconds.clamp(0.0, 90.0).toDouble();
    if (!automixOn) return;
    if (arc == FlowArc.off) {
      _flow = null;
    } else if (_flow == null || _flow!.arc != arc || _flow!.lengthMinutes != lengthMinutes) {
      _flow = SetFlow(arc, lengthMinutes: lengthMinutes);
      _flowNext = null;
      for (final q in List.of(_automixQueue)) {
        await _flowLearn(q);
      }
    }
  }
  double _baseFade = 20;

  /// Change the shape of the set, also while it is playing.
  Future<void> setFlowArc(FlowArc arc, {double lengthMinutes = 60}) async {
    if (!automixOn) return;
    if (arc == (_flow?.arc ?? FlowArc.off)) {
      // Same shape, new length: the set keeps its start time.
      _flow?.lengthMinutes = lengthMinutes;
      return;
    }
    final started = _flow?.started;
    _flow = arc == FlowArc.off ? null : SetFlow(arc, lengthMinutes: lengthMinutes);
    if (started != null) _flow?.started = started;
    _flowNext = null;
    for (final q in List.of(_automixQueue)) {
      await _flowLearn(q);
    }
  }
  int? _flowNext;
  String _flowMove = '?';
  final Map<String, FlowTrack> _flowInfo = {};
  String? flowStatus;

  Future<void> _flowLearn(String path) async {
    if (_flowInfo.containsKey(path)) return;
    var bpm = 0.0;
    CamelotKey? key;
    try {
      final stat = await File(path).stat();
      final a = await _analysisCache.get(
        path,
        stat.size,
        stat.modified.millisecondsSinceEpoch,
      );
      if (a != null) {
        bpm = a.bpm;
        key = CamelotKey.fromIndex(a.key);
      }
    } catch (_) {}
    final name = path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final hints = parseNameHints(name);
    if (bpm <= 0) bpm = hints.bpm ?? 0;
    key ??= hints.key;
    var artist = '';
    final dash = name.indexOf(' - ');
    if (dash > 0) artist = name.substring(0, dash).trim();
    _flowInfo[path] = FlowTrack(path, bpm: bpm, key: key, artist: artist);
  }

  FlowTrack? _flowOf(String path) => _flowInfo[path];

  /// "128 BPM · 8A" for a track, and how it mixes with the one playing
  /// ("Perfect", "Compatible"…), for the queue list. Empty when not known yet.
  String queueInfo(String path) {
    final c = _flowOf(path);
    if (c == null) return '';
    final parts = <String>[
      if (c.bpm > 1) '${c.bpm.round()} BPM',
      if (c.key != null) c.key!.code,
    ];
    final curPath = _automixIndex >= 0 && _automixIndex < _automixQueue.length ? _automixQueue[_automixIndex] : null;
    final cur = curPath == null ? null : _flowOf(curPath);
    if (cur?.key != null && c.key != null) parts.add(keyMatch(cur!.key!, c.key!).label);
    return parts.join(' · ');
  }

  /// The artist of a track: from the tempo/key read, else the file name.
  String _artistOf(String path) {
    final a = _flowOf(path)?.artist ?? '';
    if (a.isNotEmpty) return a;
    final name = path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final dash = name.indexOf(' - ');
    return dash > 0 ? name.substring(0, dash).replaceFirst(RegExp(r'^\d+[\.\s-]+'), '').trim() : '';
  }

  bool _avoided(String path) => Avoids.instance.rejects(
        artist: _artistOf(path),
        genre: genreOf?.call(path) ?? '',
        bpm: _flowOf(path)?.bpm ?? 0,
      );

  /// "Less of this": remember the artist / genre / tempo of the track on this
  /// deck as one to steer away from, then move off it. Returns a message for
  /// the screen.
  String automixLessLike(int deckIndex) {
    final path = deck(deckIndex).path;
    if (path == null || path.isEmpty) return 'Load a track first.';
    Avoids.instance.add(
      artist: _artistOf(path),
      genre: genreOf?.call(path) ?? '',
      bpm: _flowOf(path)?.bpm ?? 0,
    );
    DebugLog.add('automix', 'less of this: avoiding ${_artistOf(path)} / ${genreOf?.call(path) ?? ''}');
    if (automixOn && _automixDeck >= 0 && !_automixFading) {
      automixSkip(deckIndex);
    }
    notifyListeners();
    return 'OK, less like that from now on. (Reset it in the Auto DJ panel.)';
  }

  /// Looks up a track's genre (set by the app from the library tags).
  String Function(String path)? genreOf;

  /// Does [path] suit the track now playing? Same or similar genre and a
  /// tempo within 8 %. Unknown genre or tempo does not rule it out.
  bool _suits(String path, {int tier = 0}) {
    if (!Avoids.instance.isEmpty && _avoided(path)) return false;
    final curPath = _automixIndex >= 0 && _automixIndex < _automixQueue.length
        ? _automixQueue[_automixIndex]
        : null;
    if (!_inWindow(path)) return false;
    if (curPath == null || tier >= 2) return true;
    final cur = _flowOf(curPath);
    final c = _flowOf(path);
    final tol = tier == 0 ? 5.0 : 8.0;
    // A tempo not known yet does not rule a track out: it is loaded, read by
    // the engine, and checked before the mix (see _loadNext).
    if (cur != null && cur.bpm > 0 && c != null && c.bpm > 0) {
      if (bpmGapPercent(cur.bpm, c.bpm).abs() > tol) return false;
    }
    if (tier <= 1) {
      final g = genreOf;
      if (g != null && !genresSimilar(g(curPath), g(path))) return false;
    }
    return true;
  }

  // ---- Up next ------------------------------------------------------------
  // The track committed to follow the playing one. It is chosen once, loaded
  // on the idle deck, checked against the playing track and then mixed in;
  // it does not change under the mix.
  String? _upNext;
  // Tracks tried and turned down for the track now playing (tempo too far).
  final Set<String> _rejected = {};
  int _busyTicks = 0;

  int? _upNextIndex() {
    final u = _upNext;
    if (u == null) return null;
    // lastIndexOf: a replayed track is in the queue twice; the first copy is
    // the old play, so it must not be mistaken for "already played".
    final i = _automixQueue.lastIndexOf(u);
    if (i <= _automixIndex || _wasPlayed(u)) {
      _upNext = null;
      _automixPreloaded = false;
      return null;
    }
    return i;
  }

  void _clearUpNext() {
    _upNext = null;
    _automixPreloaded = false;
    _flowNext = null;
    _forceAnyTempo = false;
    _rejected.clear();
  }

  /// The committed next track, or a new pick for the given tier (0 = same
  /// genre and tempo, 1 = tempo within 15 %, 2 = anything not played).
  int? _nextUnplayed({int tier = 0}) {
    final held = _upNextIndex();
    if (held != null) return held;
    final i = _pickNext(tier);
    if (i != null) {
      _upNext = _automixQueue[i];
      _automixPreloaded = false;
    }
    return i;
  }

  /// True while an unplayed track from your Mac is still waiting in the queue.
  /// Mac tracks come before everything else, and nothing is fetched meanwhile.
  bool get macLeft {
    if (!automixOn) return false;
    for (var i = _automixIndex + 1; i < _automixQueue.length; i++) {
      final q = _automixQueue[i];
      if (MacSync.instance.isMac(q) && !_wasPlayed(q) && !failedPaths.contains(q) && _inWindow(q)) return true;
    }
    return false;
  }

  int? _pickNext(int tier) {
    final macFirst = _plist == null && macLeft;
    final pl = _plist;
    if (pl != null) {
      for (final p in pl) {
        if (_wasPlayed(p) || failedPaths.contains(p) || !File(p).existsSync()) continue;
        final i = _automixQueue.lastIndexOf(p);
        if (i > _automixIndex) return i;
      }
      // Playlist finished: back to normal automix.
      _plist = null;
      DebugLog.add('automix', 'playlist finished');
      return null;
    }
    final flow = _flow;
    if (flow != null && flow.arc != FlowArc.off) {
      final held = _flowNext;
      if (held != null &&
          held > _automixIndex &&
          held < _automixQueue.length &&
          !_wasPlayed(_automixQueue[held])) {
        return held;
      }
      final cands = <(int, FlowTrack)>[];
      for (var i = _automixIndex + 1; i < _automixQueue.length; i++) {
        final path = _automixQueue[i];
        if (_wasPlayed(path)) continue;
        if (failedPaths.contains(path)) continue;
        if (macFirst && !MacSync.instance.isMac(path)) continue;
        if (tier < 2 && _rejected.contains(path)) continue;
        if (_knownTooMild(path, tier)) continue;
        if (!_suits(path, tier: tier)) continue;
        cands.add((i, _flowOf(path) ?? FlowTrack(path)));
      }
      if (cands.isEmpty) return null;
      // A gradual ride: stay in the playing genre while it still has tracks.
      final here = _automixIndex >= 0 && _automixIndex < _automixQueue.length
          ? (genreOf?.call(_automixQueue[_automixIndex]) ?? '').trim().toLowerCase()
          : '';
      if (here.isNotEmpty) {
        final same = [for (final c in cands) if ((genreOf?.call(_automixQueue[c.$1]) ?? '').trim().toLowerCase() == here) c];
        if (same.isNotEmpty) {
          cands
            ..clear()
            ..addAll(same);
        }
      }
      final cur = _automixIndex >= 0 && _automixIndex < _automixQueue.length
          ? _flowOf(_automixQueue[_automixIndex])
          : null;
      final pick = flow.pick(cur, cands);
      if (pick == null) return null;
      _flowNext = pick.index;
      _flowMove = pick.moveLabel;
      automixFadeSeconds = (_baseFade * flow.arc.fadeScale(pick.energy)).clamp(6.0, 180.0).toDouble();
      return pick.index;
    }
    // No set flow: the best fit by tempo first, then key.
    final curPath = _automixIndex >= 0 && _automixIndex < _automixQueue.length
        ? _automixQueue[_automixIndex]
        : null;
    final cur = curPath == null ? null : _flowOf(curPath);
    int? best;
    var bestScore = -1e9;
    for (var i = _automixIndex + 1; i < _automixQueue.length; i++) {
      final path = _automixQueue[i];
      if (_wasPlayed(path)) continue;
      if (failedPaths.contains(path)) continue;
      if (macFirst && !MacSync.instance.isMac(path)) continue;
      if (tier < 2 && _rejected.contains(path)) continue;
      if (_knownTooMild(path, tier)) continue;
      if (!_suits(path, tier: tier)) continue;
      final c = _flowOf(path);
      var score = 0.0;
      if (cur != null && c != null) {
        if (cur.bpm > 0 && c.bpm > 0) score -= bpmGapPercent(cur.bpm, c.bpm).abs() * 4;
        if (cur.bpm > 0 && c.bpm <= 0) score -= 12; // unknown tempo: after the known fits
        if (cur.key != null && c.key != null) score += keyMatch(cur.key!, c.key!).score * 0.3;
      }
      // Same genre first: an exact match beats a similar one, which beats unknown.
      final g = genreOf;
      if (g != null && curPath != null) {
        final ga = g(curPath).trim().toLowerCase();
        final gb = g(path).trim().toLowerCase();
        if (ga.isNotEmpty && gb.isNotEmpty) {
          if (ga == gb) {
            score += 80;
          } else if (genresSimilar(ga, gb)) {
            score += 30;
          } else {
            score -= 60;
          }
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = i;
      }
    }
    return best;
  }

  /// The deck the Auto DJ is playing from right now (0 when idle).
  int get automixPlayingDeck => _automixDeck < 0 ? 0 : _automixDeck;
  int get automixQueueLength => _automixQueue.length;
  int get automixIndex => _automixIndex;

  Future<void> startAutomix(
    List<String> paths, {
    double fadeSeconds = 20,
    double startOffsetSeconds = 10,
    FlowArc arc = FlowArc.off,
    double lengthMinutes = 60,
    TransitionStyle style = TransitionStyle.auto,
  }) async {
    if (paths.isEmpty && !(deckA.loaded && deckA.path != null)) return;
    stopAutomix();
    // The track already on deck A (if any) starts the set; then the list.
    final onA = deckA.loaded ? deckA.path : null;
    await _loadRecent();
    await Dislikes.instance.load();
    final seen = <String>{};
    _automixQueue = [
      if (onA != null && File(onA).existsSync())
        if (seen.add(_trackKey(onA))) onA,
      for (final p in paths)
        if (File(p).existsSync() && !_wasPlayed(p) && seen.add(_trackKey(p))) p,
    ];
    if (tempoWindow?.call() != null || decadeRange != null || _kindStrict || (pickedGenres?.call().isNotEmpty ?? false)) {
      // Your tempo range: only tracks that can sit inside it start the set.
      for (final q in _automixQueue) {
        await _flowLearn(q);
      }
      final fit = _automixQueue.where(_inWindow).toList();
      if (fit.isNotEmpty) {
        _automixQueue = fit;
      } else {
        DebugLog.add('automix', 'nothing in the list fits your tempo range: starting with the closest, the helper will fetch matches');
      }
    }
    if (_automixQueue.isEmpty) {
      // Everything was played in the last 24 hours: start with the one played
      // longest ago (never a deleted one) and let the helper find new tracks.
      final again = <String>[
        for (final p in paths)
          if (File(p).existsSync() && !Dislikes.instance.hasPath(p)) p,
      ]..sort((a, b) => (_recentPlayed[_trackKey(a)] ?? 0).compareTo(_recentPlayed[_trackKey(b)] ?? 0));
      if (again.isEmpty) {
        automixStatus = 'No playable files in that list';
        notifyListeners();
        return;
      }
      _automixQueue = [again.first];
      DebugLog.add('automix', 'everything was played in the last 24 hours: starting with the oldest, new tracks will be fetched');
    }
    _automixPlayed.clear();
    _replayOk.clear();
    _fresh.clear();
    _replayPool
      ..clear()
      ..addAll({
        for (final p in paths)
          if (File(p).existsSync() &&
              !Dislikes.instance.hasPath(p) &&
              !_automixQueue.any((q) => _trackKey(q) == _trackKey(p)))
            p,
      });
    automixFadeSeconds = fadeSeconds.clamp(4.0, 180.0).toDouble();
    _baseFade = automixFadeSeconds;
    _flowNext = null;
    automixStyle = style;
    _flow = arc == FlowArc.off ? null : SetFlow(arc, lengthMinutes: lengthMinutes);
    for (final p in _automixQueue) {
      await _flowLearn(p);
    }
    automixStartOffset = startOffsetSeconds.clamp(0.0, 90.0).toDouble();
    DebugLog.add('automix', 'start with ${_automixQueue.length} tracks, flow ${arc.label}, mix starts ${automixFadeSeconds.round()} s from the end, next track starts ${automixStartOffset.round()} s in');
    automixOn = true;
    automixStatus = 'Loading first track';
    _automixBusy = true;
    notifyListeners();
    var ok = false;
    if (onA != null && _automixQueue.first == onA) {
      ok = true; // already loaded on deck A
    } else {
      // Try each track until one loads.
      while (_automixQueue.isNotEmpty && automixOn) {
        _quietLoad = true;
        try {
          ok = await loadFile(0, _automixQueue.first);
        } finally {
          _quietLoad = false;
        }
        if (ok) break;
        DebugLog.add('automix', 'first track would not load, skipping: ${_automixQueue.first}');
        _automixQueue.removeAt(0);
      }
    }
    _automixBusy = false;
    if (!automixOn) return; // stopped while loading
    if (!ok) {
      automixOn = false;
      DebugLog.flow('Automix start', false, 'none of the tracks would load');
      DebugLog.fail('automix', 'none of the tracks would load');
      automixStatus = 'None of the tracks would load';
      notifyListeners();
      return;
    }
    if (deckB.playing) {
      _engine.play(1, false);
      deckB.playing = false;
    }
    setXfader(0.0);
    final fitRate = deckA.bpm > 1 ? _winFit(deckA.bpm * (deckA.rate <= 0 ? 1 : deckA.rate)) : 1.0;
    if (fitRate != null && fitRate != 1.0) {
      // Within 8 % of your range: speed it into the range.
      setRate(0, (deckA.rate <= 0 ? 1.0 : deckA.rate) * fitRate);
      DebugLog.add('automix', 'first track sped into your tempo range: ${(deckA.bpm * deckA.rate).toStringAsFixed(1)} BPM');
    }
    _engine.play(0, true);
    deckA.playing = true;
    _automixDeck = 0;
    _automixIndex = 0;
    _markPlayed(_automixQueue.first);
    DebugLog.flow('Automix start', true);
    DebugLog.ok('automix', 'playing first track on deck 1: ${_automixQueue.first.split(RegExp(r'[\\/]')).last}');
    _clearUpNext();
    _automixFading = false;
    automixStatus = null;
    notifyListeners();
    onAutomixStart?.call();
  }

  /// Switches what comes next while automix keeps running: the track now
  /// playing carries on, then the new list follows.
  void automixSwitchTo(List<String> paths) {
    if (!automixOn || _automixIndex < 0 || _automixIndex >= _automixQueue.length) return;
    if (_automixFading) return; // wait for the mix in progress to finish
    final current = _automixQueue[_automixIndex];
    final seen = <String>{_trackKey(current)};
    _automixQueue = [
      current,
      for (final p in paths)
        if (seen.add(_trackKey(p))) p,
    ];
    _automixIndex = 0;
    _clearUpNext();
    DebugLog.ok('automix', 'switched list, ${_automixQueue.length - 1} tracks follow');
    automixStatus = 'Switched: new list plays after this track';
    notifyListeners();
  }

  void stopAutomix() {
    _plist = null;
    final wasOn = automixOn;
    if (wasOn) DebugLog.add('automix', 'stopped');
    if (_automixFading && _automixDeck >= 0) {
      _restoreMixEq(_automixDeck, 1 - _automixDeck);
    }
    automixOn = false;
    automixPaused = false;
    _pausedDecks.clear();
    _automixFading = false;
    _clearUpNext();
    _automixDeck = -1;
    _automixIndex = -1;
    _flow = null;
    if (wasOn) {
      automixStatus = null;
      notifyListeners();
      onAutomixStop?.call();
    }
  }

  /// Returns true if something on screen changed.
  DateTime? _silentSince;

  // ---- Bass out in breakdowns --------------------------------------------
  /// Cut the bass when a breakdown starts and bring it back on the drop.
  bool breakBassOn = true;
  final List<List<BreakSpan>> _breaks = [[], [], [], []];
  final List<String> _breaksKey = ['', '', '', ''];
  final List<BreakSpan?> _brkActive = [null, null, null, null];
  final List<BreakSpan?> _brkSkipped = [null, null, null, null];
  final List<double> _brkBase = [0, 0, 0, 0];
  final List<double> _brkShown = [0, 0, 0, 0];

  // ---- Auto FX -----------------------------------------------------------
  // Effects that play themselves where a DJ would use them: a high-pass sweep
  // or echo-out on the leaving track in a mix, a noise sweep and beat repeat
  // into the drop, a brake when you skip. Only on one deck at a time, and
  // never on a deck where you have an effect on yourself.
  /// Auto FX, from 0 (none) to 10 (the most).
  int autoFxLevel = 7;
  bool get autoFxOn => autoFxLevel > 0;
  bool _afxClash = false; // the two tracks in this mix fight each other

  /// Shift a clashing incoming track up or down a semitone or two so its key
  /// fits the one playing (needs key lock, which the shift turns on).
  bool autoKeyOn = false;
  final List<bool> _autoKeyed = [false, false, false, false];

  Future<void> loadAutoKey() async {
    try {
      autoKeyOn = (await SharedPreferences.getInstance()).getBool('auto_key') ?? false;
    } catch (_) {}
  }

  Future<void> setAutoKey(bool v) async {
    autoKeyOn = v;
    try {
      (await SharedPreferences.getInstance()).setBool('auto_key', v);
    } catch (_) {}
    notifyListeners();
  }
  final List<int> _afxBits = [0, 0, 0, 0];
  final List<double> _afxAmt = [0.5, 0.5, 0.5, 0.5];
  DateTime? _afxBrakeAt;

  /// Your own Next / swap press: the leaving track may spin down for it.
  void armSkipBrake() {
    _afxBrakeAt = DateTime.now();
  }

  /// Auto sync: the incoming track is tempo-matched to the playing one (beat
  /// matched). Off: it plays at its own speed.
  bool autoSyncOn = true;

  Future<void> loadAutoSync() async {
    try {
      autoSyncOn = (await SharedPreferences.getInstance()).getBool('auto_sync') ?? true;
    } catch (_) {}
  }

  Future<void> setAutoSync(bool v) async {
    autoSyncOn = v;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool('auto_sync', v);
    } catch (_) {}
  }

  Future<void> loadAutoFx() async {
    try {
      final p = await SharedPreferences.getInstance();
      // Before there were levels this was on or off.
      autoFxLevel = p.getInt('auto_fx_level') ?? ((p.getBool('auto_fx') ?? true) ? 7 : 0);
    } catch (_) {}
  }

  Future<void> setAutoFxLevel(int v) async {
    autoFxLevel = v.clamp(0, 10);
    if (!autoFxOn) {
      for (var i = 0; i < deckCount; i++) {
        _afxSet(i, 0, 0.5);
      }
    }
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setInt('auto_fx_level', autoFxLevel);
    } catch (_) {}
  }

  /// True while Auto FX is using this effect, so its pad can light up.
  bool fxAutoOn(int fx) {
    for (var i = 0; i < deckCount; i++) {
      if (deckFxOn[i].isEmpty && _afxBits[i] & (1 << fx) != 0) return true;
    }
    return false;
  }

  /// Where the mix has the filter just now (-1 low pass to 1 high pass).
  double autoFilter = 0;

  void _afxSet(int i, int bits, double amt) {
    if (!autoFxOn) bits = 0;
    if (deckFxOn[i].isNotEmpty && bits != 0) return; // yours wins
    if (bits == _afxBits[i] && (amt - _afxAmt[i]).abs() < 0.03) return;
    final was = _afxBits[i];
    _afxBits[i] = bits;
    _afxAmt[i] = amt;
    _applyDeckFx(i);
    if (was != bits) notifyListeners();
    if (was != 0 && bits == 0) DebugLog.add('fx', 'auto FX off on deck ${i + 1}');
    if (was == 0 && bits != 0) DebugLog.add('fx', 'auto FX on deck ${i + 1}: mask $bits at ${amt.toStringAsFixed(2)}');
  }

  /// During a mix: the leaving deck gets one effect, chosen from the tempo and
  /// the kind of mix. [t] is how far through the mix we are, 0 to 1.
  void _afxFade(int cur, double t) {
    if (!autoFxOn) return;
    final d = deck(cur);
    final bpm = d.bpm * (d.rate <= 0 ? 1 : d.rate);
    final kind = _plan?.kind ?? TransitionKind.smooth;
    final bAt = _afxBrakeAt;
    if (autoFxLevel >= 4 && bAt != null && DateTime.now().difference(bAt).inSeconds < 15 && _fadeLen <= 10) {
      // You pressed skip: the old track slows to a stop as the new one comes in.
      _afxSet(cur, t < 0.85 ? 512 : 0, 0.58); // a 0.7 s stop
      return;
    }
    final (bits, amt) = autoFxMove(level: autoFxLevel, kind: kind, bpm: bpm, seconds: _fadeLen, clash: _afxClash, t: t);
    _afxSet(cur, bits, amt);
  }

  void _afxClearAll() {
    _afxBrakeAt = null;
    for (var i = 0; i < deckCount; i++) {
      if (_afxBits[i] != 0) _afxSet(i, 0, 0.0);
    }
  }

  /// Not in a mix: into the drop of a breakdown, a noise sweep builds, then a
  /// beat repeat on the last beat.
  void _afxBuildTick() {
    for (var i = 0; i < deckCount; i++) {
      final d = deck(i);
      if (!autoFxOn || !automixOn || _automixFading || !d.loaded || !d.playing || d.bpm <= 1 || i != _automixDeck) {
        if (_afxBits[i] != 0 && !_automixFading) _afxSet(i, 0, 0.0);
        continue;
      }
      final rate = d.rate <= 0 ? 1.0 : d.rate;
      final beat = 60.0 / (d.bpm * rate);
      final pos = d.position;
      var bits = 0;
      var amt = 0.0;
      for (final b in breaksOf(i)) {
        if (pos >= b.end) continue;
        if (pos < b.start) break;
        final left = (b.end - pos) / rate;
        if (autoFxLevel < 6) {
          // Too low a setting for build-ups.
        } else if (left <= 1.0 * beat && autoFxLevel >= 8) {
          bits = 64 | 4096; // noise sweep carries on; the last beat repeats
          amt = autoFxDepth(0.55, autoFxLevel);
        } else if (left <= 16 * beat && (b.end - b.start) / rate >= 24 * beat) {
          bits = 64;
          amt = autoFxDepth((0.25 + 0.4 * (1 - left / (16 * beat))).clamp(0.25, 0.65).toDouble(), autoFxLevel);
        }
        break;
      }
      _afxSet(i, bits, amt);
    }
  }

  Future<void> loadBreakBass() async {
    try {
      breakBassOn = (await SharedPreferences.getInstance()).getBool('break_bass') ?? true;
    } catch (_) {}
  }

  Future<void> setBreakBass(bool v) async {
    breakBassOn = v;
    if (!v) {
      for (var i = 0; i < deckCount; i++) {
        _breakRestore(i);
      }
    }
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool('break_bass', v);
    } catch (_) {}
  }

  /// The breakdowns of the track on [i] (seconds), found once per track.
  List<BreakSpan> breaksOf(int i) {
    final d = deck(i);
    final key = '${d.path}|${d.bpm.round()}|${d.waveMax.length}';
    if (_breaksKey[i] != key) {
      _breaksKey[i] = key;
      _brkSkipped[i] = null;
      final saved = d.path == null ? null : MixData.instance.infoFor(d.path!);
      _breaks[i] = d.path == null || d.bpm <= 1
          ? const []
          : (d.waveMax.isEmpty && saved != null)
              ? saved.breaks
              : findBreaks(min: d.waveMin, max: d.waveMax, duration: d.duration, bpm: d.bpm, beatOffset: d.beatOffset);
      if (_breaks[i].isNotEmpty) {
        DebugLog.add('breaks', 'deck ${i + 1}: ${_breaks[i].length} breakdown(s) at ${[for (final b in _breaks[i]) '${b.start.round()}-${b.end.round()} s'].join(', ')}');
      }
    }
    return _breaks[i];
  }

  void _breakRestore(int i) {
    if (_brkActive[i] == null) return;
    final d = deck(i);
    d.eqLow = _brkBase[i];
    _engine.setEq(i, d.eqLow, d.eqMid, d.eqHigh);
    _brkActive[i] = null;
  }

  // ---- Silence at the edges ------------------------------------------------
  final Map<String, (double, double)> _edgeCache = {};

  /// Seconds of near-silence at the start and at the end of the track on [d].
  (double, double) _silenceEdges(DeckState d) {
    final n = math.min(d.waveMax.length, d.waveMin.length);
    if (n < 20 || d.duration <= 0) return (0.0, 0.0);
    final key = '${d.path}|$n';
    final c = _edgeCache[key];
    if (c != null) return c;
    const thr = 0.03;
    var a = 0;
    while (a < n && (d.waveMax[a] - d.waveMin[a]) < thr) {
      a++;
    }
    if (a >= n) return _edgeCache[key] = (0.0, 0.0);
    var b = n - 1;
    while (b > a && (d.waveMax[b] - d.waveMin[b]) < thr) {
      b--;
    }
    final lead = math.min(30.0, a / n * d.duration);
    final tail = math.min(30.0, (n - 1 - b) / n * d.duration);
    return _edgeCache[key] = (lead, tail);
  }

  // ---- Tempo easing ----------------------------------------------------------

  /// The Same BPM set style: every new track is played at the tempo you are
  /// hearing, and stays there.
  bool get _holdTempo => _flow?.arc == FlowArc.locked;
  int _driftDeck = -1;
  double _driftRate = 1.0;
  DateTime _driftAt = DateTime.now();

  /// After a stretched mix the track slowly returns to its own speed (about
  /// 0.08 % a second), so the set does not stay squeezed or stretched.
  bool _driftTick() {
    final i = _driftDeck;
    if (i < 0) return false;
    if (_holdTempo) {
      _driftDeck = -1;
      return false;
    }
    final now = DateTime.now();
    final dt = now.difference(_driftAt).inMilliseconds / 1000.0;
    _driftAt = now;
    final d = deck(i);
    if (!automixOn || !d.loaded || (d.rate - _driftRate).abs() > 1e-6 || masterDeck == i) {
      _driftDeck = -1; // you moved the pitch yourself: leave it
      return false;
    }
    if (_automixFading || !d.playing) return false;
    if ((d.rate - 1.0).abs() < 0.002) {
      _driftDeck = -1;
      return false;
    }
    final step = 0.0008 * dt.clamp(0.0, 1.0);
    d.rate = d.rate > 1 ? math.max(1.0, d.rate - step) : math.min(1.0, d.rate + step);
    d.synced = false;
    _driftRate = d.rate;
    _applyRate(i);
    return true;
  }

  bool _breakBassTick() {
    var changed = false;
    for (var i = 0; i < deckCount; i++) {
      final d = deck(i);
      if (!breakBassOn || !d.loaded || !d.playing || _automixFading) {
        if (_brkActive[i] != null) {
          // The mix owns the knobs during a fade; otherwise put the bass back.
          if (_automixFading) {
            _brkActive[i] = null;
          } else {
            _breakRestore(i);
            changed = true;
          }
        }
        continue;
      }
      final spans = breaksOf(i);
      if (spans.isEmpty) continue;
      final pos = d.position;
      BreakSpan? cur;
      for (final b in spans) {
        if (pos >= b.start && pos < b.end) {
          cur = b;
          break;
        }
      }
      final active = _brkActive[i];
      if (cur == null) {
        if (active != null) {
          _breakRestore(i); // the drop: bass back on the beat
          DebugLog.add('breaks', 'deck ${i + 1}: drop, bass back on');
          changed = true;
        }
        continue;
      }
      if (identical(_brkSkipped[i], cur)) continue;
      if (active == null) {
        _brkActive[i] = cur;
        _brkBase[i] = d.eqLow;
        _brkShown[i] = d.eqLow;
        DebugLog.add('breaks', 'deck ${i + 1}: breakdown, bass out');
      } else if ((d.eqLow - _brkShown[i]).abs() > 1.5) {
        // You moved the bass knob yourself: leave it to you for this break.
        _brkActive[i] = null;
        _brkSkipped[i] = cur;
        continue;
      }
      final beat = 60.0 / d.bpm;
      final frac = ((pos - cur.start) / beat).clamp(0.0, 1.0);
      final low = _brkBase[i] + (-24.0 - _brkBase[i]) * frac;
      final shown = low.clamp(-12.0, 12.0).toDouble();
      _brkShown[i] = shown;
      d.eqLow = shown;
      _engine.setEq(i, low, d.eqMid, d.eqHigh);
      changed = true;
    }
    return changed;
  }

  /// Paused by the user (the Simple screen's pause button): the Auto DJ waits
  /// instead of carrying on by itself.
  bool automixPaused = false;
  DateTime? _pausedAt;
  final List<int> _pausedDecks = [];

  void automixPauseToggle() {
    if (!automixOn || _automixDeck < 0) return;
    if (!automixPaused) {
      _pausedDecks.clear();
      for (final i in [0, 1]) {
        if (deck(i).loaded && deck(i).playing) {
          _pausedDecks.add(i);
          _engine.play(i, false);
          deck(i).playing = false;
        }
      }
      _pausedAt = DateTime.now();
      automixPaused = true;
      DebugLog.add('automix', 'paused by you');
    } else {
      // A mix in progress carries on from where it stopped.
      if (_automixFading && _pausedAt != null) {
        _automixFadeStart = _automixFadeStart.add(DateTime.now().difference(_pausedAt!));
      }
      _engine.ensureRunning();
      for (final i in _pausedDecks) {
        _engine.play(i, true);
        deck(i).playing = true;
      }
      _pausedDecks.clear();
      _pausedAt = null;
      automixPaused = false;
      _silentSince = null;
      DebugLog.add('automix', 'resumed by you');
    }
    notifyListeners();
  }

  /// Cut: drop the playing track (it is removed from the downloads) and play
  /// the next one that is ready, instantly with no mix. False when nothing is
  /// ready yet (the playing track carries on).
  /// Jump 32 beats (about 15 s) further into the playing track, on the beat.
  /// False when too little is left to do that (the caller then plays the next).
  bool automixJumpAhead() {
    if (!automixOn || _automixDeck < 0 || _automixFading) return false;
    final d = deck(_automixDeck);
    if (!d.loaded || d.duration <= 0) return false;
    final bpm = d.bpm > 1 ? d.bpm * d.rate : 0.0;
    final span = bpm > 1 ? 32 * 60 / bpm : 30.0;
    final left = d.duration - d.position;
    if (left - span < _fadeLen + 20) return false;
    if (bpm > 1) {
      _engine.beatJump(_automixDeck, 32);
      d.position = _engine.position(_automixDeck);
      _readLoop(_automixDeck);
    } else {
      seekTo(_automixDeck, d.position + span);
    }
    DebugLog.add('automix', 'jumped ahead ${span.round()} s in the playing track');
    notifyListeners();
    return true;
  }

  bool automixCut() {
    if (!automixOn || _automixDeck < 0) return false;
    if (automixUpcoming.isEmpty && !_automixFading) return false;
    // Always a blend: never stop the playing track and start another.
    return automixSkip(_automixDeck) == null;
  }

  bool _automixTick() {
    if (_deferManual && !_automixFading) {
      _deferManual = false;
      manualMixStart(prefer: _deferPrefer);
    }
    if (_manualStart && DateTime.now().difference(_manualAsked).inSeconds > 120) {
      _manualStart = false; // nothing was ready in time: stop waiting
      notifyListeners();
    }
    if (!automixOn || _automixDeck < 0) return false;
    if (automixPaused) return false;
    if (_automixBusy) {
      // A load that never finishes must not freeze automix: give it a minute.
      if (++_busyTicks > 400) {
        DebugLog.fail('automix', 'a track load took over a minute, carrying on');
        _automixBusy = false;
        _busyTicks = 0;
        _upNext = null;
        _automixPreloaded = false;
      }
      return false;
    }
    _busyTicks = 0;
    if (_automixFading) {
      final jump = _skipJump(_automixDeck);
      if (jump != 0) {
        DebugLog.add('automix', 'you moved the playing track ${jump > 0 ? 'forward' : 'back'} ${jump.abs().toStringAsFixed(0)} s during a mix: mix cancelled and planned again');
        _abortFade(_automixDeck, 1 - _automixDeck);
        return true;
      }
      _automixAdvanceFade();
      return true;
    }
    final cur = _automixDeck;
    final other = 1 - cur;
    final d = deck(cur);
    // The playing deck ran to its end (or its track was removed): carry on.
    if (!d.loaded ||
        (!d.playing && d.duration > 0 && _engine.position(cur) >= d.duration - 0.6)) {
      return _automixDeckEnded(cur, other);
    }
    if (!d.playing) {
      // The other deck is playing because you started it: it carries on.
      if (deck(other).loaded && deck(other).playing) return _automixDeckEnded(cur, other);
      // Paused or stopped: give you a few seconds, then carry on by itself so
      // the music never just stops.
      _silentSince ??= DateTime.now();
      if (DateTime.now().difference(_silentSince!).inSeconds < 6) return false;
      _silentSince = null;
      DebugLog.add('automix', 'both decks were silent: carrying on by itself');
      _engine.play(cur, true);
      d.playing = true;
      notifyListeners();
      return true;
    }
    _silentSince = null;
    // The other deck is playing because you started it: leave it alone (never
    // load a new track over it) until the current one ends.
    if (deck(other).loaded && deck(other).playing) return false;
    final jump = _skipJump(cur);
    if (jump != 0) {
      DebugLog.add('automix', 'you moved the playing track ${jump > 0 ? 'forward' : 'back'} ${jump.abs().toStringAsFixed(0)} s, timing worked out again');
    }
    final tailSil = _silenceEdges(d).$2;
    final remaining = remainingSeconds(
      position: _engine.position(cur),
      duration: d.duration,
      rate: d.rate,
    ) - (tailSil > 2 ? tailSil / (d.rate <= 0 ? 1 : d.rate) : 0.0);
    _checkNeedTrack();
    // The fit relaxes as the end gets close, so something always plays:
    // same genre and tempo, then tempo within 15 %, then anything unplayed.
    final skipping = _skipAt != null && DateTime.now().difference(_skipAt!).inMinutes < 3;
    if (!skipping) _skipAt = null;
    // Relative to the mix length, so a long blend still has a track ready
    // before it must start (fixed 45/20 s left too little time for it).
    final f = _lead;
    final tier = _manualStart ? 2 : (skipping ? 1 : (remaining > f + 45 ? 0 : (remaining > f + 20 ? 1 : 2)));
    var next = _nextUnplayed(tier: tier);
    // Keep the waiting list steady: once a track is lined up it stays next.
    if (_upNext != null && !_rejected.contains(_upNext)) {
      for (var i = _automixIndex + 1; i < _automixQueue.length; i++) {
        if (_automixQueue[i] == _upNext) {
          next = i;
          break;
        }
      }
    }
    // Never silent: with the end near and nothing new yet, replay the track
    // played longest ago (never a deleted one) while the helper keeps looking.
    if (next == null && (remaining <= f + 25 || _manualStart)) next = _pickAnyReady();
    if (next == null && (remaining <= f + 25 || _manualStart)) {
      // Last resorts: only the hard rules apply (not the tempo window or
      // picked genres), so the music never stops with Soulseek down.
      _desperate = true;
      try {
        if (_replayPick() != null) next = _nextUnplayed(tier: 2);
        if (next == null && _lastResortPick() != null) next = _nextUnplayed(tier: 2);
      } finally {
        _desperate = false;
      }
    }
    if (next == null) {
      // Nothing to put on the other deck yet: say so, and keep asking.
      final text = (fetchBusy?.call() ?? false)
          ? (fetchStatus?.call() ?? 'Finding the next track…')
          : _idleReason('No track fits yet. Looking for one (Soulseek helper), or add music.');
      if (automixStatus != text) {
        automixStatus = text;
        return true;
      }
      return false;
    }
    if (!_automixPreloaded) {
      // After a turned-down track, wait a moment before trying another so the
      // deck is not loaded and emptied over and over (that froze the screen).
      if (DateTime.now().isBefore(_loadHold)) return false;
      // Load the next track on the other deck as soon as one is chosen, so
      // both decks are loaded from the start.
      _automixBusy = true;
      _loadNext(other, _automixQueue[next], tier);
      return false;
    }
    if (_manualStart && DateTime.now().difference(_manualAsked).inSeconds > 120) _manualStart = false;
    final mixNow = skipping || _manualStart || (_mixNow && _forcePath != null && _forcePath == _automixQueue[next]);
    final early = !mixNow && remaining > _lead + 15 && _endEarly(cur, d);
    // Drop the new track in during a breakdown of the playing one: wait for
    // the break, start on a bar line inside it, and finish before it ends.
    var dropLeft = 0.0;
    if (!mixNow && !early && d.bpm > 1 && remaining <= _lead + 120) {
      final pos0 = _engine.position(cur);
      final rate0 = d.rate <= 0 ? 1.0 : d.rate;
      for (final bs in breaksOf(cur)) {
        if (pos0 >= bs.end) continue;
        if (pos0 >= bs.start - 0.2) {
          final left = (bs.end - pos0) / rate0;
          if (left >= 6 && nearBarLine(pos0, d.bpm, d.beatOffset)) {
            dropLeft = left;
          } else if (left >= 6 && remaining > left + 4) {
            return false; // inside the break: wait for the next bar line
          }
        } else if (remaining - (bs.start - pos0) / rate0 >= 12) {
          return false; // a break is coming: hold the mix for it
        }
        break;
      }
    }
    if (mixNow || early || dropLeft > 0 || shouldStartFade(remaining: remaining, fadeSeconds: _lead)) {
      var breakLeft = 0.0;
      // Tempos as heard: the outgoing speed, and the incoming one after the
      // 8 % stretch limit, so a gap that cannot be closed picks a cut or echo
      // instead of a blend that would drift out of time.
      final heardOut = d.bpm * d.rate;
      final heardIn = deck(other).bpm *
          incomingRate(outBpm: d.bpm, outRate: d.rate, inBpm: deck(other).bpm);
      if (!skipping && kindFor(automixStyle, heardOut, heardIn) == TransitionKind.breakdown) {
        final amp = [
          for (var k = 0; k < math.min(d.waveMax.length, d.waveMin.length); k++)
            (d.waveMax[k] - d.waveMin[k]).toDouble(),
        ];
        final pos = _engine.position(cur);
        final end = breakdownEnd(amp, d.duration, pos, 6);
        final barNow = d.bpm > 1 ? 4 * 60.0 / d.bpm : 2.0;
        // Wait for a breakdown on a bar line; give up when the track is nearly over.
        if (end == null || !nearBarLine(pos, d.bpm, d.beatOffset)) {
          if (remaining > 4 * barNow + 6) return false;
        } else {
          breakLeft = (end - pos) / (d.rate <= 0 ? 1 : d.rate);
        }
      }
      _dropBreakLeft = breakLeft;
      var plan = planFor(automixStyle,
          outBpm: heardOut, inBpm: heardIn, baseSeconds: skipping ? 8.0 : (automixBlendSeconds > 0 ? automixBlendSeconds : automixFadeSeconds), breakSeconds: breakLeft);
      if (dropLeft > 0 && plan.kind != TransitionKind.breakdown) {
        if (plan.seconds > dropLeft) plan = TransitionPlan(plan.kind, dropLeft);
        DebugLog.add('automix', 'dropping into a breakdown: ${dropLeft.toStringAsFixed(0)} s of break left, mix ${plan.seconds.toStringAsFixed(0)} s');
      }
      // Only a well-matched pair gets the long blend: a tempo gap over 6 % or
      // a clashing key sounds awful when overlapped for 30 s, so use a short
      // clean swap instead.
      if (!skipping && dropLeft <= 0 && plan.kind == TransitionKind.smooth && plan.seconds > 10) {
        final o = deck(cur);
        final n = deck(other);
        var g = (o.bpm > 1 && n.bpm > 1) ? o.bpm * o.rate / n.bpm : 1.0;
        if (g > 1.85 && g < 2.15) g /= 2;
        if (g > 0.46 && g < 0.54) g *= 2;
        final gap = (g - 1).abs() * 100;
        final fo = _flowOf(_automixQueue[_automixIndex]);
        final fi = _flowOf(_automixQueue[next]);
        final km = (fo?.key != null && fi?.key != null) ? keyMatch(fo!.key!, fi!.key!) : null;
        if (gap > 9 || (km != null && km.score < 60)) {
          plan = TransitionPlan(TransitionKind.quick, math.min(plan.seconds, 8.0));
          DebugLog.add('automix', 'poor match (tempo gap ${gap.toStringAsFixed(1)}%${km == null ? '' : ', key ${km.label}'}): short swap instead of a long blend');
        }
      }
      // Next / skip: always a real blend, started right now. A bar-line cut, a
      // breakdown swap or a long filter sweep would wait or sound like a restart.
      if (skipping && plan.kind != TransitionKind.smooth && plan.kind != TransitionKind.quick) {
        plan = TransitionPlan(TransitionKind.quick, 8.0);
        DebugLog.add('automix', 'skip: using a quick blend, started now');
      }
      // A cut lands on the first beat of a bar, so wait for the bar line
      // (unless the track is about to end).
      final bar = d.bpm > 1 ? 4 * 60.0 / d.bpm : 2.0;
      if (plan.onBarLine &&
          remaining > bar + 1 &&
          !nearBarLine(_engine.position(cur), d.bpm, d.beatOffset)) {
        return false;
      }
      // Start long blends on a phrase (every 8 bars) so the swap lands on a
      // section change, as a DJ counts it. Waits at most one phrase.
      if (!skipping && !mixNow && dropLeft <= 0 && plan.seconds >= 16 && d.bpm > 1 && remaining > 9 * bar + 8) {
        final phrase = bar * 8;
        final into = (_engine.position(cur) - d.beatOffset) % phrase;
        if (into > 0.07) return false;
      }
      if (_manualStart) {
        _manualStart = false;
        plan = const TransitionPlan(TransitionKind.smooth, 30.0);
        _manualMix = true;
        _manualT = 0;
        _manualTouch = DateTime.now();
        DebugLog.add('automix', 'manual blend: crossfader drives the mix, EQ follows');
      }
      _plan = plan;
      _mixNow = false;
      _skipAt = null;
      _automixBeginFade(cur, other, next);
      return true;
    }
    return false;
  }

  // ---- Ending a track early --------------------------------------------
  DateTime _earlyLogAt = DateTime(2000);

  /// True when the playing track should be mixed out now rather than at its
  /// end: it has run a while and the music has stopped changing (no build,
  /// drop or breakdown coming), or it has simply played too long.
  bool _endEarly(int cur, DeckState d) {
    if (d.bpm <= 1 || d.duration <= 0) return false;
    final rate = d.rate <= 0 ? 1.0 : d.rate;
    final pos = _engine.position(cur);
    if (earlyEndAfter <= 0 || pos / rate < earlyEndAfter) return false;
    if (!nearBarLine(pos, d.bpm, d.beatOffset)) return false;
    final n = math.min(d.waveMax.length, d.waveMin.length);
    if (n < 64) return false;
    final binSec = d.duration / n;
    final bar = 4 * 60.0 / d.bpm;
    final perBar = math.max(1, (bar / binSec).round());
    final here = (pos / binSec).round();
    // Loudness of each bar: 8 just played, 8 still to come.
    final past = <double>[], ahead = <double>[];
    for (var k = 1; k <= 8; k++) {
      final a = here - k * perBar;
      if (a < 0) return false;
      past.add(_barAmp(d, a, perBar));
    }
    for (var k = 0; k < 8; k++) {
      final a = here + k * perBar;
      if (a + perBar >= n) return false; // too near the end: the normal mix does it
      ahead.add(_barAmp(d, a, perBar));
    }
    double mean(List<double> l) => l.fold(0.0, (x, y) => x + y) / l.length;
    final mp = mean(past), ma = mean(ahead);
    if (mp <= 0 || ma <= 0) return false;
    double cv(List<double> l, double m) {
      var v = 0.0;
      for (final x in l) {
        v += (x - m) * (x - m);
      }
      return math.sqrt(v / l.length) / m;
    }
    final tooLong = pos / rate >= 360; // six minutes is plenty
    final flat = cv(past, mp) < 0.10 &&
        cv(ahead, ma) < 0.10 &&
        (ma / mp - 1).abs() < 0.12 &&
        ahead.every((x) => x > 0.6 * ma);
    if (!flat && !tooLong) return false;
    if (DateTime.now().difference(_earlyLogAt).inSeconds > 20) {
      _earlyLogAt = DateTime.now();
      DebugLog.add('automix',
          tooLong ? 'mixing out early: this track has played for 6 minutes' : 'mixing out early: the next 8 bars sound the same as the last 8 (no build or drop coming)');
    }
    return true;
  }

  double _barAmp(DeckState d, int from, int len) {
    var sum = 0.0;
    var c = 0;
    for (var k = from; k < from + len && k < d.waveMax.length && k < d.waveMin.length; k++) {
      sum += (d.waveMax[k] - d.waveMin[k]).toDouble();
      c++;
    }
    return c == 0 ? 0 : sum / c;
  }

  final Map<String, String> _genreCache = {};

  /// A track's genre: the library's, else read from the file's own tags.
  bool _fitsChoice(String path, String tag, double bpm) {
    if (_userOk.contains(path) || (askedByName?.call(path) ?? false)) return true;
    return fitsPicked(pickedGenres?.call() ?? const [],
        tag: tag,
        artist: _flowInfo[path]?.artist ?? '',
        fileName: path.split(RegExp(r'[\\/]')).last,
        bpm: bpm);
  }

  bool _fitsByLibrary(String path) => _fitsChoice(path, genreOf?.call(path) ?? '', _flowOf(path)?.bpm ?? 0);

  /// Is there a track waiting, or heard before, that does fit the choice?
  bool _anotherFits(String not) {
    final waiting = _automixIndex + 1 < _automixQueue.length ? _automixQueue.sublist(_automixIndex + 1) : const <String>[];
    return [...waiting, ..._replayPool].any((p) =>
        p != not &&
        !_rejected.contains(p) &&
        !failedPaths.contains(p) &&
        !Dislikes.instance.hasPath(p) &&
        File(p).existsSync() &&
        _fitsByLibrary(p));
  }

  Future<String> _genreFor(String path) async {
    final known = genreOf?.call(path) ?? '';
    if (known.isNotEmpty) return known;
    final c = _genreCache[path];
    if (c != null) return c;
    var g = '';
    try {
      g = (await readTrackTags(path)).genre;
    } catch (_) {}
    return _genreCache[path] = g;
  }

  /// Loads the committed next track on the idle deck, reads its real tempo
  /// and turns it down if it is too far from the playing track.
  Future<void> _loadNext(int other, String path, int tier) async {
    try {
      // Look at the file first; a bad one never reaches the deck.
      // A Mac track is only an empty stub until it is streamed in: fetch it first.
      final reach = await MacSync.instance.ensure(path);
      final bad = reach ? await AudioCheck.problem(path) : 'cannot reach the Mac';
      var ok = false;
      if (bad == null) {
        _quietLoad = true;
        try {
          ok = await loadFile(other, path);
        } finally {
          _quietLoad = false;
        }
      } else {
        DebugLog.add('automix', 'not loaded (${path.split(RegExp(r'[\\/]')).last}): $bad');
        failedPaths.add(path);
      }
      if (!automixOn || _automixDeck != 1 - other) return;
      if (!ok) {
        DebugLog.flow('Automix mix to next deck', false, 'next track would not load');
        DebugLog.fail('automix', 'next track would not load, skipped: ${path.split(RegExp(r'[\\/]')).last}');
        _automixQueue.remove(path);
        _upNext = null;
        _flowNext = null;
        automixStatus = 'Skipped a track that would not load';
        _loadHold = DateTime(2000);
        _askForTrackNow();
        return;
      }
      final out = deck(1 - other);
      final inc = deck(other);
      final old = _flowInfo[path];
      _flowInfo[path] = FlowTrack(path,
          bpm: inc.bpm > 1 ? inc.bpm : (old?.bpm ?? 0),
          key: inc.key >= 0 ? CamelotKey.fromIndex(inc.key) : old?.key,
          artist: old?.artist ?? '');
      // Genre check on the file's own tags (a new download is not in the
      // library tags yet): never dub after minimal house, except as a last
      // resort when time has run out.
      // Stick to what you chose: something else found by the app is passed
      // over, as long as there is a track that does fit to play instead.
      if (!_fitsChoice(path, await _genreFor(path), inc.bpm) && _anotherFits(path)) {
        DebugLog.add('automix', 'turned down ${path.split(RegExp(r'[\\/]')).last}: not the genre you chose');
        if (_forcePath == path) _forcePath = null;
        _rejected.add(path);
        _upNext = null;
        _flowNext = null;
        _automixPreloaded = false;
        return;
      }
      final forced = _forcePath == path || (genrePinned?.call() ?? false);
      if (!forced && tier < 2 && _automixIndex >= 0 && _automixIndex < _automixQueue.length) {
        final cg = await _genreFor(_automixQueue[_automixIndex]);
        final ng = await _genreFor(path);
        if (cg.isNotEmpty && ng.isNotEmpty && !genresSimilar(cg, ng)) {
          DebugLog.add('automix',
              'turned down ${path.split(RegExp(r'[\\/]')).last}: "$ng" does not go with "$cg", choosing another');
          _rejected.add(path);
          _upNext = null;
          _flowNext = null;
          _automixPreloaded = false;
          return;
        }
      }
      // Intensity: how dense and steady the loudness is across the track
      // (average height of the waveform against its tallest part).
      final want = intensityWanted?.call() ?? 0;
      // Only for fresh downloads, and never for a track you asked for by genre:
      // your own library is not held to the intensity bar, and a run of
      // turn-downs gives up so the decks are not loaded over and over.
      final fresh = path.contains('/soulseek/');
      if (want > 0 && _forcePath != path && _rejectStreak < 6 && (fresh || want >= 2)) {
        final n = math.min(inc.waveMax.length, inc.waveMin.length);
        if (n > 20) {
          var sum = 0.0, top = 0.0;
          for (var k = 0; k < n; k++) {
            final a = (inc.waveMax[k] - inc.waveMin[k]).toDouble();
            sum += a;
            if (a > top) top = a;
          }
          final dens = top > 0 ? sum / n / top : 0.0;
          _density[path] = dens;
          const need = [0.0, 0.40, 0.50, 0.62];
          DebugLog.add('automix',
              'intensity of ${path.split(RegExp(r'[\\/]')).last}: ${(dens * 100).round()} (wanted ${(need[want] * 100).round()})');
          if (tier < 2 && dens < need[want]) {
            DebugLog.add('automix', 'turned down: not intense enough, choosing another');
            _rejectStreak++;
            _rejected.add(path);
            _upNext = null;
            _flowNext = null;
            _automixPreloaded = false;
            return;
          }
        }
      }
      if (inc.bpm > 1 && tier < 2 && !forced && !_userOk.contains(path) && _winFit(inc.bpm) == null) {
        DebugLog.add('automix',
            'turned down ${path.split(RegExp(r'[\\/]')).last}: ${inc.bpm.round()} BPM is outside your tempo range, choosing another');
        _rejected.add(path);
        _upNext = null;
        _flowNext = null;
        _automixPreloaded = false;
        return;
      }
      final tol = forced ? (_forceAnyTempo ? 1e9 : 9.0) : (tier == 0 ? 6.0 : (tier == 1 ? 9.0 : 1e9));
      // The outgoing deck's real speed counts: after a mix it may be running at
      // -6 % and the new track can only be stretched 8 % to meet it.
      if (out.bpm > 1 && inc.bpm > 1 && bpmGapPercent(out.bpm * out.rate, inc.bpm).abs() > tol) {
        DebugLog.add('automix',
            'turned down ${path.split(RegExp(r'[\\/]')).last}: ${inc.bpm.round()} BPM against ${out.bpm.round()}, choosing another');
        _rejected.add(path);
        _upNext = null;
        _flowNext = null;
        _automixPreloaded = false;
        return;
      }
      _rejectStreak = 0;
      DebugLog.ok('automix', 'next track ready on deck ${other + 1} (${inc.bpm.round()} BPM)');
      _automixPreloaded = true;
    } catch (e) {
      DebugLog.fail('automix', 'loading the next track failed: $e');
      _upNext = null;
      _automixPreloaded = false;
    } finally {
      _automixBusy = false;
      if (!_automixPreloaded) _loadHold = DateTime.now().add(const Duration(milliseconds: 1500));
      notifyListeners();
    }
  }

  DateTime _loadHold = DateTime(2000);
  int _rejectStreak = 0;

  // How dense each track measured when it was loaded (path -> 0..1). A track
  // already found too mild is not loaded onto a deck again just to be turned
  // down again (each load blocks the screen for a moment, and long m4a files
  // for many seconds).
  final Map<String, double> _density = {};

  bool _knownTooMild(String path, int tier) {
    if (tier >= 2) return false;
    final want = intensityWanted?.call() ?? 0;
    if (want <= 0 || _forcePath == path) return false;
    final dens = _density[path];
    if (dens == null) return false;
    const need = [0.0, 0.40, 0.50, 0.62];
    return dens < need[want];
  }

  /// True while tracks are still being downloaded for automix.
  bool Function()? fetchBusy;

  /// What the helper is doing now (for the status line and the empty deck).
  String Function()? fetchStatus;

  void refresh() => notifyListeners();

  /// After a failed search, say why instead of a generic line.
  String _idleReason(String fallback) {
    final st = fetchStatus?.call() ?? '';
    return st.startsWith('Next track:') ? '$st. Trying again shortly.' : fallback;
  }

  /// Text for an empty deck while automix is looking for its next track.
  String? deckHint(int i) {
    if (!automixOn || _automixDeck < 0 || i == _automixDeck) return null;
    // Only show the helper's line while it is working, not an old result.
    final st = (fetchBusy?.call() ?? false) ? (fetchStatus?.call() ?? '') : '';
    return st.isNotEmpty ? st : automixStatus;
  }

  /// Automix started or stopped (the app switches AUTO and Soulseek with it).
  void Function()? onAutomixStart;
  void Function()? onAutomixStop;

  /// A deck finished by itself (no mix happened, for example because the next
  /// track was not ready or a mix was cancelled): load a fitting track on the
  /// other deck if needed and start it straight away.
  bool _automixDeckEnded(int cur, int other) {
    // You started the other deck yourself: it carries on as the playing deck.
    final od = deck(other);
    if (od.loaded && od.playing && (od.path ?? '').isNotEmpty) {
      final p = od.path!;
      var idx = _automixQueue.indexWhere((q) => _trackKey(q) == _trackKey(p));
      if (idx < 0) {
        _automixQueue.add(p);
        idx = _automixQueue.length - 1;
      }
      DebugLog.add('automix', 'deck ${other + 1} was started by hand: it carries on as the playing deck');
      final donePath = _automixIndex >= 0 && _automixIndex < _automixQueue.length ? _automixQueue[_automixIndex] : null;
      _automixDeck = other;
      _automixIndex = idx;
      if (donePath != null) onTrackDone?.call(donePath);
      _markPlayed(p);
      _clearUpNext();
      automixStatus = null;
      notifyListeners();
      return true;
    }
    // The deck has already ended: silence. Do not wait for a better match
    // while a track is ready; play the best one that is there.
    int? picked = _nextUnplayed(tier: 0) ?? _nextUnplayed(tier: 2) ?? _pickAnyReady();
    if (picked == null) {
      _desperate = true;
      try {
        if (_replayPick() != null) picked = _nextUnplayed(tier: 2);
        if (picked == null && _lastResortPick() != null) picked = _nextUnplayed(tier: 2);
      } finally {
        _desperate = false;
      }
    }
    if (picked == null) {
      // The deck ended and nothing suitable is queued: stay on, ask for a
      // match, and start it the moment it arrives.
      _checkNeedTrack();
      final busy = fetchBusy?.call() ?? false;
      final text = busy
          ? (fetchStatus?.call() ?? 'Finding a matching track…')
          : 'No suitable track left. Looking for one (Soulseek helper), or add music.';
      if (automixStatus != text) {
        automixStatus = text;
        return true;
      }
      return false;
    }
    final int next = picked;
    DebugLog.add('automix', 'deck ${cur + 1} finished on its own, starting deck ${other + 1} straight away');
    _automixBusy = true;
    () async {
      try {
        if (!_automixPreloaded) {
          _quietLoad = true;
          bool ok;
          try {
            ok = await loadFile(other, _automixQueue[next]);
          } finally {
            _quietLoad = false;
          }
          if (!automixOn) return;
          if (!ok) {
            DebugLog.flow('Automix mix to next deck', false, 'next track would not load');
            DebugLog.fail('automix', 'next track would not load, skipped: ${_automixQueue[next].split(RegExp(r'[\\/]')).last}');
            _automixQueue.removeAt(next);
            _flowNext = null;
            automixStatus = 'Skipped a track that would not load';
            return;
          }
        }
        final inc = deck(other);
        inc.synced = false;
        if (_holdTempo) {
          inc.rate = heldRate(outBpm: deck(cur).bpm, outRate: deck(cur).rate, inBpm: inc.bpm);
          _applyRate(other);
        }
        _engine.setFader(other, inc.fader);
        _engine.setFader(cur, deck(cur).fader);
        _engine.setEq(other, inc.eqLow, inc.eqMid, inc.eqHigh);
        _engine.setFilter(other, inc.filter);
        _engine.setXfader(crossfaderEndFor(other));
        xfader = crossfaderEndFor(other);
        final start = inc.beatOffset > 0 ? inc.beatOffset : 0.0;
        _engine.seek(other, start);
        inc.position = start;
        _engine.play(other, true);
        inc.playing = true;
        DebugLog.flow('Automix mix to next deck', true);
        final prevTrack = _flowOf(_automixQueue[_automixIndex]);
        _automixDeck = other;
        final donePath = _automixQueue[_automixIndex];
        _automixIndex = next;
        onTrackDone?.call(donePath);
        _markPlayed(_automixQueue[next]);
        if (prevTrack != null) _flow?.played(prevTrack, _flowMove);
        _clearUpNext();
        automixStatus = null;
      } finally {
        _automixBusy = false;
        notifyListeners();
      }
    }();
    return true;
  }

  /// Seconds of break left on the playing track when a breakdown swap starts (0 = not a drop swap).
  double _dropBreakLeft = 0;

  void _automixBeginFade(int cur, int other, int next) {
    final out = deck(cur);
    final inc = deck(other);
    final outPosition = _engine.position(cur);
    inc.rate = incomingRate(
      outBpm: out.bpm,
      outRate: out.rate,
      inBpm: inc.bpm,
    );
    // Tempos too far apart to match (beyond 8 % even at half/double time):
    // overlapping the beats would clash. Play the new track at its own speed
    // and do a short clean hand-over instead of a long blend.
    var rr = (out.bpm > 1 && inc.bpm > 1) ? out.bpm * out.rate / inc.bpm : 1.0;
    final rr0 = rr;
    if (rr > 1.85 && rr < 2.15) rr /= 2;
    if (rr > 0.46 && rr < 0.54) rr *= 2;
    // Half/double-time pairs are never beat-locked (the grids drift), so they
    // get the short clean hand-over like any other clash.
    // With the tempo held, a wide gap is stretched to fit and mixed as normal.
    final tempoClash = rr != rr0 || (!_holdTempo && (rr < 0.88 || rr > 1.12));
    if (tempoClash || !autoSyncOn) inc.rate = 1.0;
    if (_holdTempo) inc.rate = heldRate(outBpm: out.bpm, outRate: out.rate, inBpm: inc.bpm);
    inc.synced = false;
    if (!autoSyncOn) DebugLog.add('automix', 'auto sync is off: the new track plays at its own speed');
    _applyRate(other);
    final startRaw = incomingStartPosition(
      outPosition: outPosition,
      outBpm: out.bpm,
      outBeatOffset: out.beatOffset,
      inBpm: inc.bpm,
      inBeatOffset: inc.beatOffset,
    );
    // Skip the first part of the next track, in whole bars so the beats still line up.
    var offset = automixStartOffset;
    if (inc.bpm > 1 && offset > 0) {
      final bar = 4 * 60.0 / inc.bpm;
      offset = (offset / bar).round() * bar;
    }
    // Never plan a mix longer than what is left of the playing track, or the
    // old track ends before the new one is heard.
    final left = remainingSeconds(position: outPosition, duration: out.duration, rate: out.rate);
    final cap = left > 5 ? left - 1.0 : math.max(2.0, left - 0.3);
    _fadeLen = math.min(_plan?.seconds ?? automixFadeSeconds, cap).toDouble();
    if (_userBlend != null) {
      // You tapped a waiting track: a slow blend of your length, if it fits.
      _fadeLen = math.min(_userBlend!, cap).toDouble();
      _userBlend = null;
    }
    if (_quickNext) {
      _quickNext = false;
      _fadeLen = math.min(_fadeLen, 3.0);
    }
    if (_autoKeyed[other]) {
      _autoKeyed[other] = false;
      setKeyShift(other, 0); // an earlier automatic shift on this deck
    }
    {
      final ko = _flowOf(_automixQueue[_automixIndex])?.key;
      final ki = _flowOf(_automixQueue[next])?.key;
      if (autoKeyOn && ko != null && ki != null && inc.keyShift == 0 && keyMatch(ko, ki).score < 60) {
        final fix = semitoneFix(ko, ki.index);
        if (fix != null && fix != 0) {
          setKeyShift(other, fix);
          _autoKeyed[other] = true;
          DebugLog.add('automix', 'auto key: next track shifted ${fix > 0 ? '+' : ''}$fix semitone to fit ${ko.code}');
        }
      }
      _afxClash = tempoClash || (ko != null && ki != null && inc.keyShift == 0 && keyMatch(ko, ki).score < 40);
      if (ko != null && ki != null && _fadeLen > 12 && keyMatch(ko, ki).score < 40) {
        _fadeLen = 12; // clashing keys: keep the overlap short
        DebugLog.add('automix', 'keys clash: blend kept to 12 s');
      }
    }
    if (tempoClash && _fadeLen > 5) {
      _fadeLen = 5;
      DebugLog.add('automix', 'tempos too far apart to match: short clean hand-over at the new track\'s own speed');
    }
    if (_fadeLen < (_plan?.seconds ?? automixFadeSeconds)) {
      DebugLog.add('automix', 'only ${left.toStringAsFixed(0)} s left, mix shortened to ${_fadeLen.toStringAsFixed(0)} s');
    }
    final room = math.max(0.0, inc.duration - _fadeLen - 5);
    final leadSil = _silenceEdges(inc).$1;
    var start = math.min(math.max(startRaw + offset, leadSil > 1 ? leadSil : 0.0), room).clamp(0.0, math.max(0.0, inc.duration)).toDouble();
    // Land the new track's drop exactly on the drop of the playing track's
    // break: pick the start (in whole bars, so the beats stay locked) so that
    // the new track's first drop arrives just as the break ends.
    final breakIn = _dropBreakLeft;
    _dropBreakLeft = 0;
    if (!tempoClash && breakIn > 4 && inc.bpm > 1) {
      final amp = [
        for (var k = 0; k < math.min(inc.waveMax.length, inc.waveMin.length); k++)
          (inc.waveMax[k] - inc.waveMin[k]).toDouble(),
      ];
      final saved = inc.path == null ? null : MixData.instance.infoFor(inc.path!);
      final drop = saved != null ? saved.drop : firstDrop(amp, inc.duration, inc.bpm, inc.beatOffset);
      if (drop != null) {
        final barIn = 4 * 60.0 / inc.bpm;
        final nBars = (breakIn * (inc.rate <= 0 ? 1 : inc.rate) / barIn).round();
        final target = drop - nBars * barIn;
        if (nBars >= 1 && target >= 0 && target <= room) {
          DebugLog.add('automix', 'drop swap: new track drops at ${drop.toStringAsFixed(1)} s, starting it at ${target.toStringAsFixed(1)} s so the drops land together in ${breakIn.toStringAsFixed(1)} s');
          start = target;
        } else {
          DebugLog.add('automix', 'drop swap skipped: new track drop at ${drop.toStringAsFixed(1)} s does not fit the ${breakIn.toStringAsFixed(1)} s break');
        }
      }
    }
    _engine.seek(other, start);
    inc.position = start;
    _automixFadeFrom = crossfaderEndFor(cur);
    xfader = _automixFadeFrom;
    // Both decks open at the centre; the channel faders do the fading.
    _fadeOutBase = out.fader;
    _fadeInBase = inc.fader;
    _engine.setXfader(0.5);
    _engine.setFader(other, 0.0);
    _eqBaseOut = EqMove(_handEq[cur][0], _handEq[cur][1], _handEq[cur][2]);
    _eqBaseIn = EqMove(_handEq[other][0], _handEq[other][1], _handEq[other][2]);
    for (final h in _eqHand) {
      h.fillRange(0, 3, false);
    }
    final barReal = (inc.bpm > 1 ? 4 * 60.0 / inc.bpm : 2.0) / (inc.rate <= 0 ? 1 : inc.rate);
    _swapAt = bassSwapAt(_plan?.kind ?? TransitionKind.smooth, _fadeLen, barReal);
    _applyMixEq(cur, other, 0);
    _phaseFixed = false;
    _xfaderByHand = false;
    _engine.play(other, true);
    inc.playing = true;
    _automixFadeStart = DateTime.now();
    DebugLog.add('automix', 'mixing deck ${cur + 1} into deck ${other + 1}: ${_plan?.label ?? 'blend'}, ${_fadeLen.toStringAsFixed(1)} s (${out.bpm.round()} to ${inc.bpm.round()} BPM)');
    // Everything that decided this mix, in one line, to tune the quality.
    {
      final fo = _flowOf(_automixQueue[_automixIndex]);
      final fi = _flowOf(_automixQueue[next]);
      final km = (fo?.key != null && fi?.key != null) ? keyMatch(fo!.key!, fi!.key!) : null;
      final heardOut0 = out.bpm * (out.rate <= 0 ? 1 : out.rate);
      final heardIn0 = inc.bpm * (inc.rate <= 0 ? 1 : inc.rate);
      _mixqOut0 = heardOut0;
      _mixqIn0 = heardIn0;
      final rawGap = (out.bpm > 1 && inc.bpm > 1) ? (out.bpm * out.rate / inc.bpm - 1) * 100 : 0.0;
      final half = (rr0 != rr) ? 'half/double-time match' : 'same-time';
      final bpmFlags = <String>[
        if (tempoClash) 'TEMPO CLASH (own speed)',
        if (rawGap.abs() > 8 && !tempoClash) 'stretched ${rawGap.toStringAsFixed(1)}% to fit',
        if (out.beatOffset < 0 || inc.beatOffset < 0) 'no beat grid on one deck',
      ];
      _mixqWhy = 'blend setting ${automixBlendSeconds > 0 ? '${automixBlendSeconds.round()} s' : 'auto'}, mix-out ${automixFadeSeconds.round()} s, plan ${(_plan?.seconds ?? 0).toStringAsFixed(0)} s, used ${_fadeLen.toStringAsFixed(1)} s, track had ${left.toStringAsFixed(0)} s left';
      final barOut = out.bpm > 1 ? (((_engine.position(cur) - out.beatOffset) * out.bpm / 60.0) % 4.0 + 4.0) % 4.0 : 0.0;
      DebugLog.add(
          'mixq',
          'PLAN ${_plan?.label ?? 'blend'} | out file ${out.bpm.toStringAsFixed(1)} BPM x${(out.rate <= 0 ? 1 : out.rate).toStringAsFixed(3)} = ${heardOut0.toStringAsFixed(1)} | '
          'in file ${inc.bpm.toStringAsFixed(1)} BPM x${(inc.rate <= 0 ? 1 : inc.rate).toStringAsFixed(3)} = ${heardIn0.toStringAsFixed(1)} | '
          'raw gap ${rawGap.toStringAsFixed(1)}% ($half) | '
          'key ${fo?.key?.code ?? '?'} -> ${fi?.key?.code ?? '?'}${km == null ? '' : ' ${km.score} (${km.label})'} | '
          'out was ${barOut.toStringAsFixed(2)} beats into its bar | '
          '$_mixqWhy${bpmFlags.isEmpty ? '' : ' | ${bpmFlags.join(', ')}'}');
    }
    _mixqErr.clear();
    _mixqNextAt = 0.8;
    _mixqFixMs = 0;
    _mixqHead = '${_plan?.label ?? 'blend'} ${_fadeLen.toStringAsFixed(0)} s';
    _automixNextTarget = next;
    _automixFading = true;
    _blendHold = false;
    automixStatus = null;
  }

  double _fadeOutBase = 1;
  /// Where the DJ left each deck's EQ knobs (low, mid, high); automix puts them back here.
  final List<List<double>> _handEq = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]];

  /// Bands the DJ touched during the current mix: automix leaves those alone.
  final List<bool> _filterHand = [false, false];
  final List<List<bool>> _eqHand = [[false, false, false], [false, false, false]];
  EqMove _eqBaseOut = EqMove.none;
  EqMove _eqBaseIn = EqMove.none;
  double _swapAt = 0.6;
  bool _phaseFixed = false;

  /// Set when the DJ moves the crossfader during an automix mix; automix then
  /// stops moving it (the channel faders still fade) and leaves it where it is.
  bool _xfaderByHand = false;

  // Spots a manual skip or scrub of the playing deck: its position moves by
  // more than the time that passed.
  double _watchPos = -1;
  DateTime _watchAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _watchDeck = -1;

  /// Returns the jump in seconds (negative = back) when the playhead of the
  /// playing deck was moved by hand since the last look, else 0.
  double _skipJump(int deckIndex) {
    final d = deck(deckIndex);
    final pos = _engine.position(deckIndex);
    final now = DateTime.now();
    var jump = 0.0;
    if (_watchDeck == deckIndex && _watchPos >= 0 && d.playing) {
      final dt = now.difference(_watchAt).inMilliseconds / 1000.0;
      final expected = dt * (d.rate <= 0 ? 1 : d.rate);
      final diff = pos - _watchPos - expected;
      if (dt < 2.0 && diff.abs() > 1.5) jump = diff;
    }
    _watchDeck = deckIndex;
    _watchPos = pos;
    _watchAt = now;
    return jump;
  }

  /// A skip during a mix: undo the mix so far and let it start again from
  /// the new position (the next track stays loaded).
  void _abortFade(int cur, int other) {
    _manualMix = false;
    _manualT = 0;
    _afxClearAll();
    _mixqReport(cur, other, finished: false);
    _engine.play(other, false);
    deck(other).playing = false;
    _engine.setFader(cur, _fadeOutBase);
    _engine.setFader(other, _fadeInBase);
    _restoreMixEq(cur, other);
    if (!_xfaderByHand) {
      _engine.setXfader(crossfaderEndFor(cur));
      xfader = crossfaderEndFor(cur);
    }
    _automixFading = false;
    _automixPreloaded = true;
  }

  // ---- Mix quality monitor ---------------------------------------------
  final List<double> _mixqErr = [];
  double _mixqOut0 = 0, _mixqIn0 = 0; // tempos heard when the mix began
  String _mixqWhy = '';
  double _mixqNextAt = 0.8;
  double _mixqFixMs = 0;
  String _mixqHead = '';

  /// Beat misalignment between the two decks right now, in ms (positive: the
  /// new track is late), or null when a deck has no tempo grid.
  double? _mixqOffsetMs(int cur, int other) {
    final out = deck(cur), inc = deck(other);
    if (out.bpm <= 1 || inc.bpm <= 1) return null;
    final pOut = beatPhase(position: _engine.position(cur), bpm: out.bpm, beatOffset: out.beatOffset);
    final pIn = beatPhase(position: _engine.position(other), bpm: inc.bpm, beatOffset: inc.beatOffset);
    var delta = pOut - pIn;
    if (delta > 0.5) delta -= 1;
    if (delta < -0.5) delta += 1;
    final r = inc.rate <= 0 ? 1.0 : inc.rate;
    return -delta * 60000.0 / inc.bpm / r;
  }

  void _mixqSample(int cur, int other, double elapsed) {
    if (elapsed < _mixqNextAt) return;
    _mixqNextAt = elapsed + 1.5;
    final e = _mixqOffsetMs(cur, other);
    if (e != null) _mixqErr.add(e);
  }

  /// One line per mix in the log: tempo gap, how far the beats were apart
  /// while both played, and a verdict.
  void _mixqReport(int cur, int other, {required bool finished}) {
    final out = deck(cur), inc = deck(other);
    final eo = out.bpm * (out.rate <= 0 ? 1 : out.rate);
    final ei = inc.bpm * (inc.rate <= 0 ? 1 : inc.rate);
    final gap = eo > 1 && ei > 1 ? (ei - eo) / eo * 100 : 0.0;
    var worst = 0.0;
    for (final v in _mixqErr) {
      if (v.abs() > worst) worst = v.abs();
    }
    final drift = _mixqErr.length >= 2 ? _mixqErr.last - _mixqErr.first : 0.0;
    final verdict = _mixqErr.isEmpty
        ? 'NO BEAT GRID'
        : (worst < 25 ? 'clean' : (worst < 50 ? 'loose' : 'OFF-BEAT'));
    final errs = [for (final v in _mixqErr) v.round()].join(', ');
    String nm(DeckState d) => (d.path ?? '').split(RegExp(r'[\\/]')).last;
    DebugLog.add(
        'mixq',
        '${finished ? 'MIX' : 'MIX CANCELLED'} $verdict | $_mixqHead | '
        'now ${eo.toStringAsFixed(1)} -> ${ei.toStringAsFixed(1)} BPM (gap ${gap.toStringAsFixed(1)}%) | '
        'incoming speed ${((inc.rate <= 0 ? 1 : inc.rate) * 100 - 100).toStringAsFixed(1)}% | '
        'beat start fix ${_mixqFixMs.round()} ms | beat offset during mix (ms): [$errs] worst ${worst.round()} drift ${drift.round()} | '
        'tempo during mix: out ${_mixqOut0.toStringAsFixed(1)}->${eo.toStringAsFixed(1)}, in ${_mixqIn0.toStringAsFixed(1)}->${ei.toStringAsFixed(1)}'
        '${((eo - _mixqOut0).abs() > 0.3 || (ei - _mixqIn0).abs() > 0.3) ? ' (TEMPO MOVED DURING MIX)' : ''} | '
        'grids out ${out.beatOffset.toStringAsFixed(3)} in ${inc.beatOffset.toStringAsFixed(3)} | '
        '"${nm(out)}" -> "${nm(inc)}"');
  }

  void _applyMixEq(int cur, int other, double t) {
    final (inc, out) = eqMoves(_plan?.kind ?? TransitionKind.smooth, t, _swapAt);
    double c(double base, double off) => math.max(-24.0, base + off);
    final iL = c(_eqBaseIn.low, inc.low), iM = c(_eqBaseIn.mid, inc.mid), iH = c(_eqBaseIn.high, inc.high);
    final oL = c(_eqBaseOut.low, out.low), oM = c(_eqBaseOut.mid, out.mid), oH = c(_eqBaseOut.high, out.high);
    final di = deck(other), dc = deck(cur);
    // Show the moves on the knobs (they only reach -12 .. +12 on screen),
    // but never fight a band the DJ has taken over by hand.
    double k(double v) => v.clamp(-12.0, 12.0).toDouble();
    final iv = [iL, iM, iH], ov = [oL, oM, oH];
    final ik = [di.eqLow, di.eqMid, di.eqHigh], ok = [dc.eqLow, dc.eqMid, dc.eqHigh];
    for (var b = 0; b < 3; b++) {
      if (_eqHand[other][b]) {
        iv[b] = ik[b];
      } else {
        ik[b] = k(iv[b]);
      }
      if (_eqHand[cur][b]) {
        ov[b] = ok[b];
      } else {
        ok[b] = k(ov[b]);
      }
    }
    di.eqLow = ik[0];
    di.eqMid = ik[1];
    di.eqHigh = ik[2];
    dc.eqLow = ok[0];
    dc.eqMid = ok[1];
    dc.eqHigh = ok[2];
    _engine.setEq(other, iv[0], iv[1], iv[2]);
    _engine.setEq(cur, ov[0], ov[1], ov[2]);
    notifyListeners();
    final (fIn, fOut) = filterMoves(_plan?.kind ?? TransitionKind.smooth, t);
    if (fIn != 0 || fOut != 0 || t > 0) {
      if (!_filterHand[other]) _engine.setFilter(other, fIn != 0 ? fIn : deck(other).filter);
      if (!_filterHand[cur]) _engine.setFilter(cur, fOut != 0 ? fOut : deck(cur).filter);
      autoFilter = fOut != 0 && !_filterHand[cur] ? fOut : (_filterHand[other] ? 0 : fIn);
    }
  }

  /// Starting a deck takes a moment, so the new track lands slightly late.
  /// A fraction of a second in, measure how far its beats are from the old
  /// track's and move it onto them (it is still very quiet).
  DateTime _lastLock = DateTime.now();

  /// Keeps the new track on the beat during the mix: every half second the
  /// beat gap is measured and the new track is sped up or slowed by a hair
  /// (at most 1.2 %) until the kicks sit together again. No jumps.
  void _lockPhase(int cur, int other) {
    if (DateTime.now().difference(_lastLock).inMilliseconds < 500) return;
    _lastLock = DateTime.now();
    final out = deck(cur);
    final inc = deck(other);
    if (out.bpm <= 1 || inc.bpm <= 1) return;
    final heardOut = out.bpm * out.rate;
    final heardIn = inc.bpm * inc.rate;
    if ((heardOut - heardIn).abs() / heardOut > 0.02) return; // own speed: nothing to lock
    final pOut = beatPhase(position: _engine.position(cur), bpm: out.bpm, beatOffset: out.beatOffset);
    final pIn = beatPhase(position: _engine.position(other), bpm: inc.bpm, beatOffset: inc.beatOffset);
    var delta = pOut - pIn;
    if (delta > 0.5) delta -= 1;
    if (delta < -0.5) delta += 1;
    _nudgeBend[other] = delta.abs() < 0.01 ? 0.0 : (delta * 0.05).clamp(-0.012, 0.012).toDouble();
    _applyRate(other);
  }

  void _fixMixPhase(int cur, int other) {
    final out = deck(cur);
    final inc = deck(other);
    if (out.bpm <= 1 || inc.bpm <= 1) return;
    final pOut = beatPhase(position: _engine.position(cur), bpm: out.bpm, beatOffset: out.beatOffset);
    final pIn = beatPhase(position: _engine.position(other), bpm: inc.bpm, beatOffset: inc.beatOffset);
    var delta = pOut - pIn;
    if (delta > 0.5) delta -= 1;
    if (delta < -0.5) delta += 1;
    DebugLog.add('automix', 'beat check: new track is ${(-delta * 60000.0 / inc.bpm / (inc.rate <= 0 ? 1 : inc.rate)).round()} ms off the beat (grid out ${out.beatOffset.toStringAsFixed(3)} in ${inc.beatOffset.toStringAsFixed(3)})');
    _mixqFixMs = -delta * 60000.0 / inc.bpm / (inc.rate <= 0 ? 1 : inc.rate);
    if (delta.abs() < 0.01) return;
    final target = (_engine.position(other) + delta * 60.0 / inc.bpm)
        .clamp(0.0, math.max(0.0, inc.duration))
        .toDouble();
    _engine.seek(other, target);
    inc.position = target;
  }

  void _restoreMixEq(int cur, int other) {
    for (final e in [(other, _eqBaseIn), (cur, _eqBaseOut)]) {
      final d = deck(e.$1);
      final base = [e.$2.low, e.$2.mid, e.$2.high];
      final now = [d.eqLow, d.eqMid, d.eqHigh];
      for (var b = 0; b < 3; b++) {
        if (!_eqHand[e.$1][b]) now[b] = base[b];
      }
      d.eqLow = now[0];
      d.eqMid = now[1];
      d.eqHigh = now[2];
      _engine.setEq(e.$1, now[0], now[1], now[2]);
    }
    for (final h in _eqHand) {
      h.fillRange(0, 3, false);
    }
    _filterHand.fillRange(0, 2, false);
    autoFilter = 0;
    notifyListeners();
    _engine.setFilter(other, deck(other).filter);
    _engine.setFilter(cur, deck(cur).filter);
  }
  double _fadeInBase = 1;

  void _automixAdvanceFade() {
    final cur = _automixDeck;
    final other = 1 - cur;
    // You moved the crossfader: Auto DJ takes the blend back 1 s after you let
    // go (25 s if you never touched it).
    final touched = _manualT > 0.001;
    if (_manualMix && !_blendHold && DateTime.now().difference(_manualTouch).inMilliseconds > (touched ? 1000 : 25000)) {
      // Left alone: carry on by itself from where the slider was.
      _automixFadeStart = DateTime.now().subtract(Duration(milliseconds: (_manualT * _fadeLen * 1000).round()));
      _manualMix = false;
    }
    final elapsed = _manualMix
        ? _manualT * _fadeLen
        : DateTime.now().difference(_automixFadeStart).inMilliseconds / 1000.0;
    // The on-screen crossfader moves in a straight line; the sound uses the
    // two channel faders on a smooth curve: the new track rises gently from
    // silence (sin squared) while the old one falls away (cosine).
    if (!_xfaderByHand) {
      xfader = crossfaderAt(
        elapsed: elapsed,
        fadeSeconds: _fadeLen,
        from: _automixFadeFrom,
        to: crossfaderEndFor(other),
      );
    }
    final t = (elapsed / _fadeLen).clamp(0.0, 1.0);
    _fadeProgress = t;
    final (gIn, gOut) = gains(_plan?.kind ?? TransitionKind.smooth, t);
    _engine.setFader(other, _fadeInBase * gIn);
    _engine.setFader(cur, _fadeOutBase * gOut);
    _applyMixEq(cur, other, t);
    _afxFade(cur, t);
    _mixqSample(cur, other, elapsed);
    if (!_phaseFixed && elapsed >= 0.35) {
      _phaseFixed = true;
      _fixMixPhase(cur, other);
      _lastLock = DateTime.now();
    } else if (_phaseFixed && elapsed < _fadeLen - 1.0) {
      _lockPhase(cur, other);
    }
    if (elapsed >= _fadeLen) {
      _manualMix = false;
      _manualT = 0;
      _afxClearAll();
      _mixqReport(cur, other, finished: true);
      _nudgeBend[other] = 0;
      _applyRate(other);
      _driftDeck = other;
      _driftRate = deck(other).rate;
      _driftAt = DateTime.now();
      _engine.play(cur, false);
      deck(cur).playing = false;
      // Put both faders back and park the crossfader on the new deck.
      _engine.setFader(cur, _fadeOutBase);
      _engine.setFader(other, _fadeInBase);
      _restoreMixEq(cur, other);
      if (!_xfaderByHand) {
        _engine.setXfader(crossfaderEndFor(other));
        xfader = crossfaderEndFor(other);
      }
      DebugLog.flow('Automix mix to next deck', true);
      DebugLog.ok('automix', 'mix finished, deck ${other + 1} now playing');
      _automixDeck = other;
      final prevTrack = _flowOf(_automixQueue[_automixIndex]);
      final donePath = _automixQueue[_automixIndex];
      _automixIndex = _automixNextTarget;
      onTrackDone?.call(donePath);
      _markPlayed(_automixQueue[_automixIndex]);
      if (prevTrack != null) _flow?.played(prevTrack, _flowMove);
      _clearUpNext();
      _automixFading = false;
      if (_pendingSkip) {
        _pendingSkip = false;
        final pf = _pendingPrefer;
        _pendingPrefer = null;
        Future.microtask(() => automixSkip(_automixDeck, prefer: pf));
      }
    }
  }

  /// True when the track is in the running automix list.
  bool inAutomixQueue(String path) => automixOn && _automixQueue.contains(path);

  /// A track has been played through in automix and is no longer needed.
  void Function(String path)? onTrackDone;

  /// Called when a library file turns out to be missing.
  void Function(String path)? onFileMissing;

  bool _quietLoad = false;

  Future<bool> loadFile(
    int deckIndex,
    String path, {
    String? title,
    String? artist,
  }) async {
    DebugLog.add('load', 'deck ${deckIndex + 1} requested: ${path.split(RegExp(r'[\\/]')).last}');
    loadingDeck = deckIndex;
    loadingTitle = title ?? path.split(RegExp(r'[\\/]')).last;
    loadingPath = path;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 16));

    // A track that lives on the Mac is streamed in first (it is only an empty
    // stub on the phone until a deck needs it).
    if (!await MacSync.instance.ensure(path)) {
      loadingDeck = null;
      loadingTitle = null;
      loadingPath = null;
      failedPaths.add(path);
      engineError = 'Cannot reach the Mac. Is the Terminal window still open, on the same Wi-Fi?';
      notifyListeners();
      return false;
    }

    // Never put half a track on a deck: decode it through first. Automix
    // deletes a cut-off file and finds another; a hand-picked one is refused.
    final cut = await AudioCheck.incomplete(path);
    if (cut != null) {
      loadingDeck = null;
      loadingTitle = null;
      loadingPath = null;
      failedPaths.add(path);
      DebugLog.add('load', 'REFUSED ${path.split(RegExp(r'[\\/]')).last}: $cut');
      if (_quietLoad) {
        try {
          await File(path).delete();
        } catch (_) {}
        onFileMissing?.call(path);
        DebugLog.add('automix', 'deleted a cut-off track and choosing another: ${path.split(RegExp(r'[\\/]')).last}');
      } else {
        engineError = 'Not loaded: this track is $cut. Remove it (bin) and choose "Remove and get it again".';
      }
      notifyListeners();
      return false;
    }

    TrackAnalysis? cached;
    try {
      final stat = await File(path).stat();
      cached = await _analysisCache.get(
        path,
        stat.size,
        stat.modified.millisecondsSinceEpoch,
      );
    } catch (_) {}

    final ok = _engine.load(
      deckIndex,
      path,
      bpm: cached?.bpm,
      key: cached?.key,
      beatOffset: cached?.beatOffset,
    );
    final d = deck(deckIndex);
    if (!ok) {
      loadingDeck = null;
      loadingTitle = null;
      loadingPath = null;
      failedPaths.add(path);
      final name = title ?? path.split(RegExp(r'[\\/]')).last;
      var detail = _engine.lastError();
      try {
        final f = File(path);
        if (!f.existsSync()) {
          detail = 'The file is gone (moved or deleted). It has been removed from the library.';
          onFileMissing?.call(path);
        } else {
          final len = f.lengthSync();
          final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '?';
          if (len == 0) {
            detail = 'The file is empty (0 bytes): the download did not save. Delete it and fetch again.';
          } else if (detail.isNotEmpty) {
            detail = '$detail [.$ext, ${(len / 1048576).toStringAsFixed(1)} MB]';
          }
        }
      } catch (e) {
        detail = 'Android will not let the app open this file ($e).';
      }
      DebugLog.flow('Load a track on a deck', false, detail);
      DebugLog.add('load', 'FAILED $path -> $detail | ${await DebugLog.describeFile(path)}');
      // Auto DJ loading for itself: no error banner, it just finds another.
      if (!_quietLoad) {
        engineError = detail.isNotEmpty
            ? 'Could not load $name - $detail'
            : 'Could not decode $name (need MP3, WAV, FLAC, Opus, or AAC M4A).';
      }
      notifyListeners();
      return false;
    }
    loadedPaths.add(path);
    DebugLog.flow('Load a track on a deck', true);
    DebugLog.ok('load', 'deck ${deckIndex + 1} loaded: ${path.split(RegExp(r'[\\/]')).last}');
    d.path = path;
    d.title = title ?? path.split(RegExp(r'[\\/]')).last;
    d.artist = artist ?? '';
    d.loaded = true;
    d.playing = false;
    d.position = 0;
    d.duration = _engine.duration(deckIndex);
    d.bpm = _engine.bpm(deckIndex);
    d.key = _engine.key(deckIndex);
    d.keyShift = 0;
    _engine.setKeyShift(deckIndex, 0);
    d.beatOffset = _engine.beatOffset(deckIndex);
    d.rate = 1;
    d.synced = false;
    if (masterDeck == deckIndex) _followMasterBpm(deckIndex);
    d.hotcues.fillRange(0, d.hotcues.length, -1.0);
    d.loopEnabled = false;
    d.loopStart = 0;
    d.loopEnd = 0;
    final wave = _engine.waveform(deckIndex);
    d.waveMin = wave.min;
    d.waveMax = wave.max;
    _engine.setRate(deckIndex, 1);
    _nudgeBend[deckIndex] = 0;
    _engine.setGain(deckIndex, d.gain);
    _engine.setFader(deckIndex, d.fader);
    _engine.setFilter(deckIndex, d.filter);
    _engine.setEq(deckIndex, d.eqLow, d.eqMid, d.eqHigh);

    if (cached == null) {
      try {
        final file = File(path);
        final stat = await file.stat();
        await _analysisCache.put(
          path: path,
          size: stat.size,
          mtime: stat.modified.millisecondsSinceEpoch,
          bpm: d.bpm,
          key: d.key,
          beatOffset: d.beatOffset,
        );
      } catch (_) {}
    }

    loadingDeck = null;
    loadingTitle = null;
    loadingPath = null;
    _followMasterBpm(deckIndex);
    notifyListeners();
    return true;
  }

  /// Re-read a track that was just re-analyzed, so a deck holding it picks up
  /// the new BPM and beat grid instead of keeping the stale one.
  Future<void> reloadIfLoaded(
    String path, {
    String? title,
    String? artist,
  }) async {
    for (var i = 0; i < deckCount; i++) {
      final d = deck(i);
      if (d.path != path) continue;
      await loadFile(
        i,
        path,
        title: title ?? d.title,
        artist: artist ?? d.artist,
      );
    }
  }

  void playPause(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded) {
      DebugLog.fail('deck', 'play pressed on deck ${deckIndex + 1} but nothing is loaded');
      return;
    }
    final next = !d.playing;
    _engine.play(deckIndex, next);
    d.playing = next;
    DebugLog.ok('deck', 'deck ${deckIndex + 1} ${next ? 'playing' : 'paused'}: ${d.title}');
    // A synced deck finds the master's beat again every time it starts.
    if (next && d.synced) _alignPhase(deckIndex);
    if (next) _logTrack(deckIndex);
    if (next && d.path != null) _countPlay(d.path!);
    notifyListeners();
  }

  final List<bool> _jogResume = [false, false, false, false];

  /// Finger down on the jog platter: the track stops dead, like a vinyl-mode
  /// controller. Turning the platter then moves the playhead.
  void jogTouch(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    _jogResume[deckIndex] = d.playing;
    if (d.playing) {
      _engine.play(deckIndex, false);
      d.playing = false;
      notifyListeners();
    }
  }

  /// Finger up: if the track was playing, it carries on from where the
  /// platter was left (and finds the master's beat again if synced).
  void jogRelease(int deckIndex) {
    final d = deck(deckIndex);
    if (!_jogResume[deckIndex]) return;
    _jogResume[deckIndex] = false;
    if (!d.loaded || d.playing) return;
    _engine.play(deckIndex, true);
    d.playing = true;
    if (d.synced) _alignPhase(deckIndex);
    notifyListeners();
  }

  /// Waveform tap: jump exactly 4 beats toward the tap. No grid snap —
  /// integer beat jumps keep relative phase.
  void seek(int deckIndex, double seconds) {
    final d = deck(deckIndex);
    if (!d.loaded) return;

    final target = seconds.clamp(0.0, math.max(0.0, d.duration)).toDouble();
    if (d.bpm > 1) {
      final dir = target.compareTo(d.position);
      if (dir == 0) return;
      _engine.beatJump(deckIndex, dir * 4);
      d.position = _engine.position(deckIndex);
      _readLoop(deckIndex);
      notifyListeners();
      return;
    }

    seekTo(deckIndex, target);
  }

  /// Absolute seek (overview scrub / pause nudge). Ignores beat-jump mode.
  void seekTo(int deckIndex, double seconds) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    final target = seconds.clamp(0.0, math.max(0.0, d.duration)).toDouble();
    _engine.seek(deckIndex, target);
    d.position = target;
    _readLoop(deckIndex);
    notifyListeners();
  }

  void setGain(int deckIndex, double v) {
    deck(deckIndex).gain = v;
    _engine.setGain(deckIndex, v);
    notifyListeners();
  }

  void setFader(int deckIndex, double v) {
    deck(deckIndex).fader = v;
    _engine.setFader(deckIndex, v);
    notifyListeners();
  }

  void setEq(int deckIndex, {double? low, double? mid, double? high}) {
    final d = deck(deckIndex);
    d.eqLow = low ?? d.eqLow;
    d.eqMid = mid ?? d.eqMid;
    d.eqHigh = high ?? d.eqHigh;
    final vals = [low, mid, high];
    final mine = [d.eqLow, d.eqMid, d.eqHigh];
    for (var b = 0; b < 3; b++) {
      if (vals[b] == null) continue;
      _handEq[deckIndex][b] = mine[b];
      if (_automixFading) _eqHand[deckIndex][b] = true; // your move wins over the mix
    }
    _engine.setEq(deckIndex, d.eqLow, d.eqMid, d.eqHigh);
    notifyListeners();
  }

  void setFilter(int deckIndex, double amount) {
    deck(deckIndex).filter = amount;
    if (_automixFading) _filterHand[deckIndex] = true;
    _engine.setFilter(deckIndex, amount);
    notifyListeners();
  }

  void setXfader(double x) {
    if (_automixFading) _xfaderByHand = true; // the DJ takes over the crossfader
    xfader = x;
    _engine.setXfader(x);
    notifyListeners();
  }

  void setMaster(double v) {
    master = v;
    _engine.setMaster(v * blend);
    notifyListeners();
  }

  /// 0 is silent (the radio alone), 1 is the level you set.
  void setBlend(double v) {
    blend = v.clamp(0.0, 1.0);
    _engine.setMaster(master * blend);
    notifyListeners();
  }

  void setRate(int deckIndex, double rate) {
    final d = deck(deckIndex);
    // A tempo change in the middle of a mix moves both tracks together, or the
    // beats would slide apart for the rest of the blend.
    if (automixOn && _automixFading && (deckIndex == _automixDeck || deckIndex == 1 - _automixDeck)) {
      final before = d.rate <= 0 ? 1.0 : d.rate;
      final f = rate / before;
      final o = 1 - deckIndex;
      if (o < 2 && deck(o).loaded && f.isFinite && f > 0 && (f - 1).abs() > 1e-6) {
        deck(o).rate = (deck(o).rate <= 0 ? 1.0 : deck(o).rate) * f;
        deck(o).synced = false;
        _applyRate(o);
        DebugLog.add('mixq', 'tempo changed during a mix (${((f - 1) * 100).toStringAsFixed(1)}%): both decks moved together');
      }
    }
    d.rate = rate;
    d.synced = false;
    _applyRate(deckIndex);
    _followMasterBpm(deckIndex);
    notifyListeners();
  }

  /// CUE button. While playing: jump back to the cue point and stop.
  /// While stopped: set the cue point where the playhead is.
  void cue(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    if (d.playing) {
      _engine.jumpCue(deckIndex);
      _engine.play(deckIndex, false);
      d.playing = false;
      d.position = _engine.position(deckIndex);
    } else {
      _engine.setCue(deckIndex);
    }
    notifyListeners();
  }

  /// Hot cue pad: sets the cue if empty, otherwise jumps to it.
  void hotcue(int deckIndex, int index) {
    final d = deck(deckIndex);
    if (!d.loaded || index < 0 || index >= d.hotcues.length) return;
    if (d.hotcues[index] < 0) {
      _engine.setHotcue(deckIndex, index, -1);
      d.hotcues[index] = _engine.hotcue(deckIndex, index);
    } else {
      _engine.jumpHotcue(deckIndex, index);
      d.position = _engine.position(deckIndex);
    }
    notifyListeners();
  }

  void clearHotcue(int deckIndex, int index) {
    final d = deck(deckIndex);
    if (!d.loaded || index < 0 || index >= d.hotcues.length) return;
    _engine.clearHotcue(deckIndex, index);
    d.hotcues[index] = -1;
    notifyListeners();
  }

  void setKeylock(int deckIndex, bool enabled) {
    final d = deck(deckIndex);
    d.keylock = enabled;
    _engine.setKeylock(deckIndex, enabled);
    notifyListeners();
  }

  // ---- Sampler: eight pads that fire short sounds into the master.
  static const int samplerSlots = 8;
  final List<String?> samplePaths = List<String?>.filled(samplerSlots, null);
  final List<String> sampleNames = List<String>.filled(samplerSlots, '');
  double samplerVolume = 0.9;

  Future<bool> loadSample(int slot, String path) async {
    final ok = _engine.samplerLoad(slot, path);
    if (ok) {
      samplePaths[slot] = path;
      sampleNames[slot] = path.split(Platform.pathSeparator).last.replaceFirst(RegExp(r'\.[^.]+$'), '');
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('sample_$slot', path);
      } catch (_) {}
      notifyListeners();
    }
    return ok;
  }

  Future<void> clearSample(int slot) async {
    samplePaths[slot] = null;
    sampleNames[slot] = '';
    _engine.samplerStop(slot);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('sample_$slot');
    } catch (_) {}
    notifyListeners();
  }

  void fireSample(int slot) {
    if (samplePaths[slot] != null) _engine.samplerFire(slot);
  }

  void stopSample(int slot) => _engine.samplerStop(slot);

  void setSamplerVolume(double v) {
    samplerVolume = v;
    _engine.samplerVolume(v);
    notifyListeners();
  }

  Future<void> restoreSamples() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (var i = 0; i < samplerSlots; i++) {
        final p = prefs.getString('sample_$i');
        if (p != null && File(p).existsSync()) await loadSample(i, p);
      }
    } catch (_) {}
  }

  // ---- Headphone cue.
  /// 0 off, 1 splitter cable (master left, cue right), 2 multichannel interface.
  int cueMode = 0;
  double cueVolume = 0.8;
  /// 0 = cue only, 1 = master only in the headphones.
  double cueMix = 0.0;

  void setCueMode(int mode, {double? volume, double? mix}) {
    cueMode = mode;
    if (volume != null) cueVolume = volume;
    if (mix != null) cueMix = mix;
    _engine.setCueMode(cueMode, cueVolume, cueMix);
    notifyListeners();
  }

  void toggleDeckCue(int deckIndex) {
    final d = deck(deckIndex);
    d.cue = !d.cue;
    _engine.setCueDeck(deckIndex, d.cue);
    if (d.cue && cueMode == 0) setCueMode(1);
    notifyListeners();
  }

  void setKeyShift(int deckIndex, int semitones) {
    final d = deck(deckIndex);
    d.keyShift = semitones.clamp(-6, 6);
    if (d.keyShift != 0 && !d.keylock) setKeylock(deckIndex, true);
    _engine.setKeyShift(deckIndex, d.keyShift.toDouble());
    notifyListeners();
  }

  void toggleKeylock(int deckIndex) =>
      setKeylock(deckIndex, !deck(deckIndex).keylock);

  final List<double> _nudgeBend = [0, 0, 0, 0]; // temporary pitch bend while held
  final List<Timer?> _nudgeHold = [null, null, null, null];

  /// The one deck every synced deck follows, or -1 when there is none.
  int masterDeck = -1;

  void _applyRate(int deckIndex) {
    final d = deck(deckIndex);
    final effective = (d.rate * (1.0 + _nudgeBend[deckIndex])).clamp(0.5, 2.0);
    _engine.setRate(deckIndex, effective);
  }

  /// ±0.1 BPM (heard tempo). Rate is derived from the track's original BPM.
  void nudgeBpm(int deckIndex, double delta) {
    final d = deck(deckIndex);
    if (!d.loaded || d.bpm <= 0) return;
    final heard = d.bpm * d.rate;
    final tenths = (heard * 10).round() + (delta * 10).round();
    final next = (tenths / 10.0).clamp(d.bpm * 0.5, d.bpm * 2.0);
    d.rate = next / d.bpm;
    d.synced = false;
    _applyRate(deckIndex);
    _followMasterBpm(deckIndex);
    notifyListeners();
  }

  /// Hold to briefly speed up (+) or slow down (−) for beatmatching.
  /// While paused, the same buttons jog the playhead so you can cue visually.
  void startNudge(int deckIndex, {required bool faster}) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    _nudgeHold[deckIndex]?.cancel();
    if (d.playing) {
      _nudgeBend[deckIndex] = faster ? 0.08 : -0.08;
      _applyRate(deckIndex);
      notifyListeners();
      return;
    }
    _jogPaused(deckIndex, faster: faster);
    _nudgeHold[deckIndex] = Timer(const Duration(milliseconds: 350), () {
      _nudgeHold[deckIndex] = Timer.periodic(const Duration(milliseconds: 50), (
        _,
      ) {
        if (!deck(deckIndex).playing) {
          _jogPaused(deckIndex, faster: faster);
        }
      });
    });
  }

  void endNudge(int deckIndex) {
    _nudgeHold[deckIndex]?.cancel();
    _nudgeHold[deckIndex] = null;
    _nudgeBend[deckIndex] = 0;
    _applyRate(deckIndex);
    notifyListeners();
  }

  void _jogPaused(int deckIndex, {required bool faster}) {
    final d = deck(deckIndex);
    if (!d.loaded || d.playing) return;
    const step = 0.04; // 40 ms — visible on the 8 s zoom window, still fine
    final t = (d.position + (faster ? step : -step))
        .clamp(0.0, math.max(0.0, d.duration))
        .toDouble();
    _engine.seek(deckIndex, t);
    d.position = t;
    notifyListeners();
  }

  void setLoop(int deckIndex, bool enabled, [double? bars]) {
    final d = deck(deckIndex);
    if (bars != null) d.loopBars = bars.clamp(0.25, 8.0);
    d.loopEnabled = enabled;
    _engine.setLoop(deckIndex, enabled, d.loopBars);
    _readLoop(deckIndex);
    notifyListeners();
  }

  static const loopBeats = [1.0, 2.0, 4.0, 8.0, 16.0, 32.0];

  void halfLoop(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    final beats = d.loopBars * 4;
    final i = loopBeats.indexWhere((b) => (b - beats).abs() < 0.05);
    final next = i <= 0 ? loopBeats.first : loopBeats[i - 1];
    setLoop(deckIndex, d.loopEnabled, next / 4.0);
  }

  void doubleLoop(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    final beats = d.loopBars * 4;
    var i = loopBeats.indexWhere((b) => (b - beats).abs() < 0.05);
    if (i < 0) i = 0;
    final next = i >= loopBeats.length - 1 ? loopBeats.last : loopBeats[i + 1];
    setLoop(deckIndex, d.loopEnabled, next / 4.0);
  }

  void _readLoop(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loopEnabled) {
      d.loopStart = 0;
      d.loopEnd = 0;
      return;
    }
    d.loopStart = _engine.loopStart(deckIndex);
    d.loopEnd = _engine.loopEnd(deckIndex);
  }

  /// A jump of a fraction of a beat (a nudge to line a track up with the
  /// other one): moves the play position by that part of a beat.
  void nudgeBeats(int deckIndex, double beats) {
    final d = deck(deckIndex);
    if (!d.loaded || d.bpm <= 1) return;
    final delta = beats * 60.0 / d.bpm;
    seekTo(deckIndex, _engine.position(deckIndex) + delta);
  }

  void beatJump(int deckIndex, int beats) {
    _engine.beatJump(deckIndex, beats);
    deck(deckIndex).position = _engine.position(deckIndex);
    _readLoop(deckIndex);
    notifyListeners();
  }

  /// MASTER button: make this deck the tempo and beat reference. Only one
  /// deck can be master. Pressing it again on the master clears it.
  void setMasterDeck(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    if (masterDeck == deckIndex) {
      masterDeck = -1;
      notifyListeners();
      return;
    }
    masterDeck = deckIndex;
    d.synced = false;
    _followMasterBpm(deckIndex);
    notifyListeners();
  }

  /// SYNC button: follow the master. Matches the tempo and moves the playhead
  /// onto the master's beat. A paused deck finds the beat when it starts.
  /// With no master chosen yet, the playing deck (else the first loaded deck)
  /// becomes master.
  void sync(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded || masterDeck == deckIndex) return;
    if (masterDeck < 0 || !deck(masterDeck).loaded) {
      final pick = _pickMaster(deckIndex);
      if (pick < 0) return;
      masterDeck = pick;
      deck(pick).synced = false;
    }
    _nudgeBend[deckIndex] = 0;
    d.synced = true;
    _applySlaveTempo(deckIndex);
    if (d.playing) _alignPhase(deckIndex);
    notifyListeners();
  }

  /// Long press on SYNC: stop following the master.
  void unsync(int deckIndex) {
    deck(deckIndex).synced = false;
    notifyListeners();
  }

  int _pickMaster(int except) {
    var fallback = -1;
    for (var i = 0; i < deckCount; i++) {
      if (i == except || !deck(i).loaded) continue;
      if (deck(i).playing) return i;
      if (fallback < 0) fallback = i;
    }
    return fallback;
  }

  /// Move [deckIndex] by less than half a beat so its beats fall exactly on
  /// the master's beats. Does nothing unless the master is playing.
  void _alignPhase(int deckIndex) {
    final m = masterDeck;
    if (m < 0 || m == deckIndex) return;
    final d = deck(deckIndex);
    final md = deck(m);
    if (!d.loaded || !md.loaded || !md.playing) return;
    if (d.bpm <= 1 || md.bpm <= 1) return;
    final posM = _engine.position(m);
    final posF = _engine.position(deckIndex);
    final pm = beatPhase(
      position: posM,
      bpm: md.bpm,
      beatOffset: md.beatOffset,
    );
    final pf = beatPhase(
      position: posF,
      bpm: d.bpm,
      beatOffset: d.beatOffset,
    );
    var delta = pm - pf;
    if (delta > 0.5) delta -= 1;
    if (delta < -0.5) delta += 1;
    final target = (posF + delta * 60.0 / d.bpm)
        .clamp(0.0, math.max(0.0, d.duration))
        .toDouble();
    _engine.seek(deckIndex, target);
    d.position = target;
    _readLoop(deckIndex);
  }

  double _tempoMatchRate(DeckState slave, DeckState master) {
    final slaveBpm = slave.bpm <= 0 ? 1.0 : slave.bpm;
    return (master.bpm * master.rate / slaveBpm).clamp(0.5, 2.0);
  }

  void _applySlaveTempo(int slave) {
    final d = deck(slave);
    if (masterDeck < 0 || masterDeck == slave) return;
    final master = deck(masterDeck);
    if (!d.loaded || !master.loaded) return;
    d.rate = _tempoMatchRate(d, master);
    _applyRate(slave);
  }

  /// If [deckIndex] is the master, keep every synced deck matched to it.
  void _followMasterBpm(int deckIndex) {
    if (deckIndex != masterDeck) return;
    for (var i = 0; i < deckCount; i++) {
      if (i != deckIndex && deck(i).synced) _applySlaveTempo(i);
    }
  }

  /// Change the beat-grid tempo only. The audio keeps its speed.
  void setGridBpm(int deckIndex, double bpm) {
    final d = deck(deckIndex);
    if (!d.loaded) return;
    final next = bpm.clamp(20.0, 400.0).toDouble();
    d.bpm = next;
    _engine.setBpm(deckIndex, next);
    if (d.synced) _applySlaveTempo(deckIndex);
    _followMasterBpm(deckIndex);
    notifyListeners();
    _persistAnalysis(d);
  }

  /// Fix a detected tempo that is twice too fast.
  void halveGridBpm(int deckIndex) {
    final d = deck(deckIndex);
    if (d.bpm > 1) setGridBpm(deckIndex, d.bpm / 2);
  }

  /// Fix a detected tempo that is half the real one.
  void doubleGridBpm(int deckIndex) {
    final d = deck(deckIndex);
    if (d.bpm > 1) setGridBpm(deckIndex, d.bpm * 2);
  }

  /// Move the grid so a beat falls exactly at the playhead. Pause on a kick
  /// drum, then tap this.
  void setBeatHere(int deckIndex) {
    final d = deck(deckIndex);
    if (!d.loaded || d.bpm <= 1) return;
    final beat = 60.0 / d.bpm;
    var phase = (d.position - d.beatOffset) % beat;
    if (phase < 0) phase += beat;
    if (phase > beat / 2) phase -= beat;
    nudgeGrid(deckIndex, phase);
  }

  void nudgeGrid(int deckIndex, double seconds) {
    _engine.nudgeGrid(deckIndex, seconds);
    final d = deck(deckIndex);
    d.beatOffset = _engine.beatOffset(deckIndex);
    notifyListeners();
    _persistAnalysis(d);
  }

  /// Shift the painted grid. Negative = earlier (yellow moves left).
  void shiftGridBeats(int deckIndex, int beats) {
    final d = deck(deckIndex);
    if (!d.loaded || d.bpm <= 1) return;
    nudgeGrid(deckIndex, beats * (60.0 / d.bpm));
  }

  void shiftGridMs(int deckIndex, int milliseconds) {
    if (!deck(deckIndex).loaded) return;
    nudgeGrid(deckIndex, milliseconds / 1000.0);
  }

  Future<void> _persistAnalysis(DeckState d) async {
    final path = d.path;
    if (path == null || path.isEmpty || d.bpm <= 0) return;
    try {
      final stat = await File(path).stat();
      await _analysisCache.put(
        path: path,
        size: stat.size,
        mtime: stat.modified.millisecondsSinceEpoch,
        bpm: d.bpm,
        key: d.key,
        beatOffset: d.beatOffset,
      );
    } catch (_) {}
  }

  Future<void> setExternalMixer(bool enabled) async {
    if (mixerOffer != null) {
      mixerOffer = null;
      notifyListeners();
    }
    var deviceId = 0;
    var usbChannels = 4;
    usbDeviceName = '';
    usbDeviceId = 0;
    await UsbOutput.stopPlayback();
    if (enabled && Platform.isAndroid) {
      final usb = await UsbOutput.find();
      if (usb != null) {
        deviceId = usb.id;
        usbDeviceName = usb.name;
        if (usb.channels >= 8) usbChannels = 8;
      }
    }
    final prepared = _engine.setExternalMixer(enabled);
    if (enabled && prepared && Platform.isAndroid) {
      final res = await UsbOutput.startPlayback(
        engineHandle: _engine.nativeHandle,
        deviceId: deviceId,
        channels: usbChannels,
      );
      externalMixer = res.ok;
      if (res.ok) {
        usbDeviceId = res.routedId != 0 ? res.routedId : deviceId;
        if (res.routedName.isNotEmpty) usbDeviceName = res.routedName;
        engineError = null;
      } else {
        await UsbOutput.stopPlayback();
        engineError =
            'This USB device cannot take Deck A and Deck B on separate '
            'channels; audio stayed on the phone.';
        _engine.setExternalMixer(false);
        externalMixer = false;
      }
    } else if (enabled && !prepared) {
      engineError = '4-channel USB open failed; audio stayed on phone stereo.';
      externalMixer = false;
    } else {
      externalMixer = false;
      if (!enabled) engineError = null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _usbSub?.cancel();
    _ticker.cancel();
    _nudgeHold[0]?.cancel();
    _nudgeHold[1]?.cancel();
    UsbOutput.stopPlayback();
    _engine.dispose();
    super.dispose();
  }
}
