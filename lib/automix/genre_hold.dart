import 'dart:math' as math;

import 'package:sidedeck/automix/genre_drift.dart';

/// Stays on one genre of those chosen for a good while, instead of a new one
/// for every track. Moves to a related one when it can.
class GenreHold {
  GenreHold({this.stay = const Duration(minutes: 20), math.Random? random}) : _random = random ?? math.Random();

  Duration stay;

  /// How long to stay on a genre in a set of [minutes]: a Journey is one long
  /// ride, a sixth of its length on each (20 to 45 minutes).
  static Duration stayFor(double minutes, {required bool journey}) =>
      Duration(minutes: journey ? (minutes / 6).round().clamp(20, 45) : 20);
  final math.Random _random;
  String? _genre;
  DateTime? _since;

  /// The genre to fetch now. The first of [pool] to start with.
  String pick(List<String> pool, DateTime now) {
    if (_genre == null || !pool.contains(_genre)) {
      _genre = pool.first;
      _since = now;
    } else if (pool.length > 1 && now.difference(_since!) >= stay) {
      final others = [for (final g in pool) if (g != _genre) g];
      final related = relatedGenres(_genre!);
      final near = [for (final g in others) if (related.contains(g)) g];
      final from = near.isNotEmpty ? near : others;
      _genre = from[_random.nextInt(from.length)];
      _since = now;
    }
    return _genre!;
  }
}
