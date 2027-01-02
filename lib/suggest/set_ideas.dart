import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:sidedeck/automix/set_flow.dart';
import 'package:sidedeck/automix/set_order.dart';
import 'package:sidedeck/suggest/artist_map.dart';

/// A track that could go in a set. [bpm] is 0 and [label] empty when Deezer
/// does not say.
class SetIdea {
  const SetIdea({required this.track, required this.bpm, required this.label, required this.seconds, required this.theirs});

  final ArtistTrack track;
  final double bpm;
  final String label;
  final int seconds;
  final bool theirs; // by the artist the set is built round
}

/// A set round one artist: some of theirs, mostly artists like them, near
/// their tempo and favouring the labels they release on.
class SetIdeas {
  static Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    final r = await http.get(Uri.https('api.deezer.com', path, query)).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// A label name without the words most labels share.
  static String labelKey(String label) => label
      .toLowerCase()
      .replaceAll(RegExp(r'\b(records|recordings|recording|music|label|ltd|limited|digital|the)\b'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  /// 2 for the same label, 1 for a sister label (one name inside the other).
  static int labelMatch(String label, Set<String> theirs) {
    final k = labelKey(label);
    if (k.isEmpty) return 0;
    if (theirs.contains(k)) return 2;
    return theirs.any((t) => ' $t '.contains(' $k ') || ' $k '.contains(' $t ')) ? 1 : 0;
  }

  /// How far [bpm] is from [want] in percent, counting half and double time.
  static double tempoGap(double bpm, double want) {
    if (bpm <= 0 || want <= 0) return 0;
    return [bpm, bpm * 2, bpm / 2].map((b) => (b - want).abs() / want * 100).reduce(math.min);
  }

  /// Picks about 30 % by the artist and 70 % by others, best fit first, then
  /// puts them in the order the set style asks for.
  static List<SetIdea> pick(List<SetIdea> pool, Set<String> labels, FlowArc arc, int minutes, {math.Random? random}) {
    final tempos = [for (final i in pool) if (i.theirs && i.bpm > 0) i.bpm]..sort();
    final want = tempos.isEmpty ? 0.0 : tempos[tempos.length ~/ 2];
    final rnd = random ?? math.Random();
    final score = <SetIdea, double>{
      for (final i in pool)
        i: labelMatch(i.label, labels) * 3 + (i.bpm > 0 && tempoGap(i.bpm, want) <= 6 ? 2 : 0) + rnd.nextDouble(),
    };
    List<SetIdea> best(bool theirs) => [for (final i in pool) if (i.theirs == theirs && tempoGap(i.bpm, want) <= 10) i]
      ..sort((a, b) => score[b]!.compareTo(score[a]!));
    final count = math.max(3, (minutes / 4.5).ceil());
    final own = best(true), others = best(false);
    final fromOwn = math.min(own.length, (count * 0.3).round());
    final chosen = [...own.take(fromOwn), ...others.take(count - fromOwn)];
    if (chosen.length < count) chosen.addAll(own.skip(fromOwn).take(count - chosen.length));
    final flow = [
      for (var n = 0; n < chosen.length; n++)
        (FlowTrack('$n', bpm: chosen[n].bpm, artist: chosen[n].track.by), chosen[n].seconds * 1000),
    ];
    final order = orderSet(flow, minutes, arc, random: rnd).paths;
    return [for (final p in order) chosen[int.parse(p)]];
  }

  /// Gathers tracks to choose from. Takes up to half a minute.
  static Future<({List<SetIdea> pool, Set<String> labels})> gather(String artist, List<ArtistTrack> own) async {
    final near = await ArtistMap.near(artist);
    final labels = <String>{};
    final albums = <int, String>{};
    final pool = <SetIdea>[];
    Future<void> learn(ArtistTrack t, bool theirs) async {
      try {
        final full = await _get('/track/${t.id}');
        final album = ((full['album'] as Map?)?['id'] as num?)?.toInt() ?? 0;
        var label = albums[album];
        if (label == null && album > 0) {
          label = '${(await _get('/album/$album'))['label'] ?? ''}';
          albums[album] = label;
        }
        if (theirs && labelKey(label ?? '').isNotEmpty) labels.add(labelKey(label!));
        pool.add(SetIdea(
            track: t,
            bpm: (full['bpm'] as num?)?.toDouble() ?? 0,
            label: label ?? '',
            seconds: (full['duration'] as num?)?.toInt() ?? 270,
            theirs: theirs));
      } catch (_) {} // this one is left out
    }

    final wanted = <(ArtistTrack, bool)>[for (final t in ([for (final o in own) if (o.id > 0) o]..shuffle()).take(20)) (t, true)];
    for (final name in ([...near.$2.take(16)]..shuffle()).take(10)) {
      try {
        final found = (await ArtistMap.find(name)).artist;
        if (found == null) continue;
        final top = (await _get('/artist/${found['id']}/top', {'limit': '6'}))['data'] as List? ?? const [];
        for (final t in top.cast<Map>()) {
          wanted.add((
            (
              id: (t['id'] as num).toInt(),
              title: '${t['title']}',
              by: '${(t['artist'] as Map?)?['name'] ?? name}',
              preview: '${t['preview'] ?? ''}',
              page: 'https://www.deezer.com/track/${t['id']}',
              year: 0,
            ),
            false,
          ));
        }
      } catch (_) {}
    }
    // A few at a time, to stay inside Deezer's request limit.
    for (var i = 0; i < wanted.length; i += 5) {
      await Future.wait([for (final w in wanted.skip(i).take(5)) learn(w.$1, w.$2)]);
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    return (pool: pool, labels: labels);
  }
}
