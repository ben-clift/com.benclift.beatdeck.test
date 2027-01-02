import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sidedeck/state/library_controller.dart';
import 'package:sidedeck/suggest/artist_map.dart';
import 'package:sidedeck/suggest/auto_fetch.dart';
import 'package:sidedeck/suggest/discover.dart';
import 'package:sidedeck/suggest/suggest_service.dart';
import 'package:sidedeck/theme/theme_settings.dart';

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Where to hear the whole of a track.
Future<void> showFullStream(BuildContext context, ArtistTrack t) async {
  final q = Uri.encodeComponent('${t.by} ${t.title}');
  final home = t.page.contains('youtu') ? 'YouTube (listed on Discogs)' : (t.page.contains('discogs.com') ? 'Discogs' : 'Deezer');
  final sites = [
    (home, t.page),
    ('SoundCloud', 'https://soundcloud.com/search/sounds?q=$q'),
    ('YouTube', 'https://www.youtube.com/results?search_query=$q'),
  ];
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: ThemeSettings.instance.panel,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text('Full track: ${t.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        for (final (site, url) in sites)
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: Text('Open on $site'),
            subtitle: const Text('Hold to copy the link'),
            onTap: () async {
              Navigator.pop(ctx);
              var ok = false;
              try {
                ok = (await const MethodChannel('sidedeck/audio').invokeMethod<bool>('openUrl', {'url': url})) ?? false;
              } catch (_) {}
              if (!ok && context.mounted) _say(context, 'Could not open $site.');
            },
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: url));
              Navigator.pop(ctx);
              _say(context, 'Link copied.');
            },
          ),
      ]),
    ),
  );
}

/// Asks for the free Discogs token; true when one was saved.
Future<bool> askDiscogsToken(BuildContext context) async {
  final c = TextEditingController(text: Discover.token);
  final typed = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Add Discogs'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Free: sign in at discogs.com, open Settings, Developers, tap "Generate new token" and paste it here.'),
        const SizedBox(height: 8),
        TextField(controller: c, decoration: const InputDecoration(hintText: 'Paste token')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
      ],
    ),
  );
  if (typed == null) return false;
  await Discover.saveToken(typed);
  return Discover.token.isNotEmpty;
}

/// A track with its preview, download and full-stream buttons.
class TrackRow extends StatelessWidget {
  const TrackRow({super.key, required this.track, required this.playing, required this.onPlay, this.library, this.note = ''});

  final ArtistTrack track;
  final bool playing;
  final VoidCallback onPlay;
  final LibraryController? library;
  final String note; // extra, after the artist's name

  @override
  Widget build(BuildContext context) {
    final t = ThemeSettings.instance;
    final silent = track.preview.isEmpty;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 8),
      leading: IconButton(
        tooltip: silent ? 'No preview' : '30-second preview',
        icon: Icon(silent ? Icons.music_off : (playing ? Icons.stop_circle : Icons.play_circle)),
        color: t.accentA,
        onPressed: silent ? null : onPlay,
      ),
      title: Text(track.title),
      subtitle: Text([track.by, if (note.isNotEmpty) note, if (silent) 'no preview'].join('  ·  ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (library != null)
          IconButton(
            tooltip: 'Download',
            icon: const Icon(Icons.download),
            onPressed: () {
              AutoFetch.instance.enqueueTracks([Suggestion(track.by, track.title, 0, 'your request')], library!);
              _say(context, 'Getting ${track.title}. It goes in your library when it arrives.');
            },
          ),
        IconButton(tooltip: 'Full track', icon: const Icon(Icons.open_in_new), onPressed: () => showFullStream(context, track)),
      ]),
    );
  }
}
