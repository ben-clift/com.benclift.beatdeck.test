import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sidedeck/soulseek/slsk_setup.dart';
import 'package:sidedeck/state/library_controller.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/artist_sets.dart';
import 'package:sidedeck/suggest/auto_fetch.dart';
import 'package:sidedeck/suggest/suggest_service.dart';
import 'package:sidedeck/theme/theme_settings.dart';

typedef _Track = ({String title, String by, String preview, String page});

/// One artist: every track and remix listed for them, and DJ sets to play,
/// open or (where the uploader allows it) download.
class ArtistPage extends StatefulWidget {
  const ArtistPage({super.key, required this.name, required this.library});

  final String name;
  final LibraryController library;

  @override
  State<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends State<ArtistPage> {
  static const _player = MethodChannel('beatdeck/preview');
  static const _web = MethodChannel('sidedeck/audio');
  late final Future<List<_Track>> _tracks = ArtistMap.allTracks(widget.name);
  late final Future<List<DjSet>> _sets = ArtistSets.find(widget.name);
  String _playing = ''; // what is sounding: a link or a file
  String _title = ''; // of the set in the player bar
  int _pos = 0, _dur = 0;
  bool _paused = false, _loading = false;
  Timer? _tick;
  final Map<String, double> _progress = {}; // downloads under way, 0 to 1
  final Map<String, String> _saved = {}; // download link -> file

  @override
  void dispose() {
    _tick?.cancel();
    _player.invokeMethod<void>('stop').catchError((_) {});
    super.dispose();
  }

  void _say(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _stop() async {
    _tick?.cancel();
    await _player.invokeMethod<void>('stop').catchError((_) {});
    if (mounted) {
      setState(() {
        _playing = '';
        _title = '';
        _loading = false;
      });
    }
  }

  /// [title] is given for a set, which gets the player bar.
  Future<void> _play(String source, {String title = ''}) async {
    if (_playing == source) return _stop();
    _tick?.cancel();
    setState(() {
      _playing = source;
      _title = title;
      _pos = 0;
      _dur = 0;
      _paused = false;
      _loading = true;
    });
    try {
      await _player.invokeMethod<void>('play', {'path': source, 'startMs': 0, 'lenMs': title.isEmpty ? 31000 : 24 * 3600 * 1000});
    } catch (_) {
      if (mounted && _playing == source) {
        _say('Could not play that. Try the web link.');
        await _stop();
      }
      return;
    }
    if (!mounted || _playing != source) return;
    setState(() => _loading = false);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) async {
      final s = await _player.invokeMapMethod<String, dynamic>('state').catchError((_) => null);
      if (!mounted || _playing != source) return;
      if (s == null) {
        await _stop();
        return;
      }
      setState(() {
        _pos = s['pos'] as int;
        _dur = s['dur'] as int;
      });
    });
  }

  Future<void> _openWeb(String url) async {
    var ok = false;
    try {
      ok = (await _web.invokeMethod<bool>('openUrl', {'url': url})) ?? false;
    } catch (_) {}
    if (!ok) _copy(url);
  }

  void _copy(String url) {
    Clipboard.setData(ClipboardData(text: url));
    _say('Link copied.');
  }

  /// Fetched the same way as the rest of your music.
  void _getTrack(_Track t) {
    AutoFetch.instance.enqueueTracks([Suggestion(t.by, t.title, 0, 'your request')], widget.library);
    _say('Getting ${t.title}. It goes in your library when it arrives.');
  }

  /// Sets are kept apart from your tracks, so Auto DJ never picks a two-hour
  /// file as its next track.
  Future<void> _getSet(DjSet s) async {
    if (_progress.containsKey(s.download)) return;
    setState(() => _progress[s.download] = 0);
    File? part;
    final client = http.Client();
    try {
      final dir = Directory(p.join(p.dirname(SlskSetup.dirFor(widget.library)), 'dj_sets'));
      await dir.create(recursive: true);
      final name = '${s.by} - ${s.title}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
      final file = p.join(dir.path, '${name.length > 90 ? name.substring(0, 90) : name}.mp3');
      final got = await client.send(http.Request('GET', Uri.parse(s.download))).timeout(const Duration(seconds: 30));
      if (got.statusCode != 200) throw Exception('HTTP ${got.statusCode}');
      part = File('$file.part');
      final sink = part.openWrite();
      var done = 0, shown = 0;
      await for (final chunk in got.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        done += chunk.length;
        if (done - shown > 500000 && mounted) {
          shown = done;
          final all = got.contentLength ?? 0;
          setState(() => _progress[s.download] = all > 0 ? done / all : 0);
        }
      }
      await sink.close();
      await part.rename(file);
      _saved[s.download] = file;
      _say('Saved. Tap play to hear it without using data.');
    } catch (_) {
      if (part != null && await part.exists()) await part.delete();
      _say('The download failed. Try again, or use the web link.');
    } finally {
      client.close();
      if (mounted) setState(() => _progress.remove(s.download));
    }
  }

  static String _time(int seconds) {
    final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
    return '${h > 0 ? '$h:${m.toString().padLeft(2, '0')}' : '$m'}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: t.bg,
        appBar: AppBar(
          backgroundColor: t.bg,
          title: Text(widget.name),
          bottom: const TabBar(tabs: [Tab(text: 'Tracks'), Tab(text: 'Remixes'), Tab(text: 'DJ sets')]),
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(child: TabBarView(children: [_trackList(false), _trackList(true), _setList()])),
            if (_title.isNotEmpty) _bar(),
          ]),
        ),
      ),
    );
  }

  Widget _trackList(bool remixes) {
    final t = ThemeSettings.instance;
    return FutureBuilder<List<_Track>>(
      future: _tracks,
      builder: (_, got) {
        if (got.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (got.hasError) return const Center(child: Text('Could not look that up. Check your internet.'));
        final list = [for (final x in got.data!) if (ArtistSets.isRemix(x.title) == remixes) x];
        final cloud = 'https://soundcloud.com/search/sounds?q=${Uri.encodeQueryComponent('${widget.name}${remixes ? ' remix' : ''}')}';
        // One extra row at the top: the same search on SoundCloud.
        return ListView.builder(
          itemCount: list.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              return ListTile(
                dense: true,
                leading: const Icon(Icons.cloud),
                title: Text(list.isNotEmpty ? 'Search SoundCloud' : '${remixes ? 'No remixes' : 'No tracks'} listed. Search SoundCloud'),
                onTap: () => _openWeb(cloud),
                onLongPress: () => _copy(cloud),
              );
            }
            final x = list[i - 1];
            return ListTile(
              dense: true,
              leading: IconButton(
                tooltip: '30-second preview',
                icon: Icon(_playing == x.preview && x.preview.isNotEmpty ? Icons.stop_circle : Icons.play_circle),
                color: t.accentA,
                onPressed: x.preview.isEmpty ? null : () => _play(x.preview),
              ),
              title: Text(x.title),
              subtitle: Text(x.by),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Download', icon: const Icon(Icons.download), onPressed: () => _getTrack(x)),
                IconButton(tooltip: 'Open web link', icon: const Icon(Icons.open_in_new), onPressed: () => _openWeb(x.page)),
              ]),
              onLongPress: () => _copy(x.page),
            );
          },
        );
      },
    );
  }

  Widget _setList() {
    final t = ThemeSettings.instance;
    return FutureBuilder<List<DjSet>>(
      future: _sets,
      builder: (_, got) {
        final sets = got.data ?? const <DjSet>[];
        return ListView(children: [
          if (got.connectionState != ConnectionState.done)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (sets.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('No sets found to play here. Try these sites:')),
          for (final s in sets)
            ListTile(
              leading: s.stream.isEmpty
                  ? const Icon(Icons.public)
                  : IconButton(
                      icon: Icon(_playing == (_saved[s.download] ?? s.stream) ? Icons.stop_circle : Icons.play_circle),
                      color: t.accentA,
                      onPressed: () => _play(_saved[s.download] ?? s.stream, title: s.title),
                    ),
              onTap: s.stream.isEmpty ? () => _openWeb(s.page) : null,
              title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([s.source, s.by, if (s.seconds > 0) _time(s.seconds), if (s.stream.isEmpty) 'opens on the site' else if (s.download.isEmpty) 'stream only'].join('  ·  ')),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (_progress.containsKey(s.download))
                  SizedBox(width: 24, height: 24, child: CircularProgressIndicator(value: _progress[s.download] == 0 ? null : _progress[s.download]))
                else if (_saved.containsKey(s.download))
                  const Icon(Icons.check)
                else if (s.download.isNotEmpty)
                  IconButton(tooltip: 'Download', icon: const Icon(Icons.download), onPressed: () => _getSet(s)),
                IconButton(tooltip: 'Open web link', icon: const Icon(Icons.open_in_new), onPressed: () => _openWeb(s.page)),
              ]),
              onLongPress: () => _copy(s.page),
            ),
          const Divider(),
          for (final (site, url) in ArtistSets.searches(widget.name))
            ListTile(
              dense: true,
              leading: const Icon(Icons.open_in_new),
              title: Text('Search $site'),
              onTap: () => _openWeb(url),
              onLongPress: () => _copy(url),
            ),
        ]);
      },
    );
  }

  Widget _bar() {
    final t = ThemeSettings.instance;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Column(children: [
        Row(children: [
          IconButton(
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
            color: t.accentA,
            onPressed: _loading
                ? null
                : () {
                    _player.invokeMethod<void>(_paused ? 'resume' : 'pause').catchError((_) {});
                    setState(() => _paused = !_paused);
                  },
          ),
          Expanded(child: Text(_loading ? 'Loading $_title…' : _title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          IconButton(icon: const Icon(Icons.close), onPressed: _stop),
        ]),
        if (_dur > 0)
          Row(children: [
            Text(_time(_pos ~/ 1000), style: TextStyle(color: t.muted, fontSize: 12)),
            Expanded(
              child: Slider(
                value: _pos.clamp(0, _dur).toDouble(),
                max: _dur.toDouble(),
                onChanged: (v) => setState(() => _pos = v.round()),
                onChangeEnd: (v) => _player.invokeMethod<void>('seek', {'ms': v.round()}).catchError((_) {}),
              ),
            ),
            Text(_time(_dur ~/ 1000), style: TextStyle(color: t.muted, fontSize: 12)),
          ]),
      ]),
    );
  }
}
