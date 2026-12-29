import 'dart:math' as math;

import 'package:sidedeck/automix/set_flow.dart';

/// "Make me a 1hr Burning Man set": reads the request, then picks and orders
/// tracks so their energy (tempo) and keys follow the shape of the set.
class SetRequest {
  const SetRequest(this.minutes, this.style, this.arc);

  final int minutes;

  /// The matching style label, or null when none was named.
  final String? style;
  final FlowArc arc;

  static const _aliases = {
    'burning man': 'Burning Man house',
    'burningman': 'Burning Man house',
    'playa': 'Burning Man house',
    'dnb': 'Drum & bass',
    'd&b': 'Drum & bass',
    'drum and bass': 'Drum & bass',
    'disco': 'Disco & funk',
    'reggae': 'Reggae & dub',
    'hiphop': 'Hip hop',
    'psy trance': 'Psytrance',
    'afro': 'Afrobeats',
    'chill': 'Chill out',
  };

  static SetRequest parse(String text, List<String> styles) {
    final s = text.toLowerCase();
    var minutes = 0.0;
    final h = RegExp(r'(\d+(?:\.\d+)?)\s*(?:hours|hour|hrs|hr|h)(?![a-z])').firstMatch(s);
    if (h != null) minutes += double.parse(h.group(1)!) * 60;
    final m = RegExp(r'(\d+)\s*(?:minutes|minute|mins|min|m)(?![a-z])').firstMatch(s);
    if (m != null) minutes += int.parse(m.group(1)!);
    if (minutes == 0) {
      minutes = s.contains('half an hour') || s.contains('half hour') ? 30 : 60;
    }

    // The longest name in the request wins ("hard techno" over "techno").
    final names = <String, String>{for (final l in styles) l.toLowerCase(): l, ..._aliases};
    String? style;
    var best = 0;
    for (final e in names.entries) {
      if (e.key.length > best && styles.contains(e.value) && RegExp('(?<![a-z])${RegExp.escape(e.key)}(?![a-z])').hasMatch(s)) {
        style = e.value;
        best = e.key.length;
      }
    }

    final arc = s.contains('warm up') || s.contains('warm-up') || s.contains('warmup')
        ? FlowArc.warmup
        : s.contains('peak')
            ? FlowArc.peak
            : s.contains('cool down') || s.contains('cool-down') || s.contains('wind down')
                ? FlowArc.cooldown
                : s.contains('build')
                    ? FlowArc.build
                    : FlowArc.journey;
    return SetRequest(minutes.round().clamp(15, 480), style, arc);
  }
}

/// Seconds a track takes up in a set, allowing for the blend into the next.
double slotSeconds(int durationMs) => durationMs <= 0 ? 270 : math.max(durationMs / 1000 - 30, 60);

/// Picks from [pool] and orders until [minutes] are filled, or the pool runs
/// out. Each pool entry is a track and its length in milliseconds.
({List<String> paths, double seconds}) orderSet(
  List<(FlowTrack, int)> pool,
  int minutes,
  FlowArc arc, {
  math.Random? random,
}) {
  final total = minutes * 60.0;
  final left = [...pool];
  final flow = SetFlow(arc, lengthMinutes: minutes.toDouble(), random: random);
  final out = <String>[];
  var seconds = 0.0;
  FlowTrack? last;
  while (left.isNotEmpty && seconds < total) {
    // SetFlow reads progress from its start time, so place it where this
    // track will fall in the finished set.
    flow.started = DateTime.now().subtract(Duration(seconds: seconds.round()));
    final pick = flow.pick(last, [for (var i = 0; i < left.length; i++) (i, left[i].$1)]);
    if (pick == null) break;
    final (track, ms) = left.removeAt(pick.index);
    flow.played(track, pick.moveLabel);
    out.add(track.path);
    seconds += slotSeconds(ms);
    last = track;
  }
  return (paths: out, seconds: seconds);
}
