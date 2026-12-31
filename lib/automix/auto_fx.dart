import 'package:sidedeck/automix/transition_style.dart';

/// Which effects Auto FX puts on the leaving track [t] of the way through a
/// mix (0 to 1), as a mask of pad numbers (see DjController.fxNames), and how
/// deep. (0, 0) is none.
///
/// [level] is your setting, 0 to 10: 0 is nothing; 1 to 3 only the filter;
/// 4 to 6 adds echo and reverb; 7 to 10 adds spiral and roll. Every step also
/// goes a little deeper.
(int, double) autoFxMove({
  required int level,
  required TransitionKind kind,
  required double bpm,
  required double seconds,
  required bool clash,
  required double t,
}) {
  const echo = 1 << 0, reverb = 1 << 1, roll = 1 << 7, hipass = 1 << 8, dub = 1 << 10, spiral = 1 << 11;
  const none = (0, 0.0);
  if (level <= 0 || t >= 0.98) return none;
  // The filter style already sweeps both tracks.
  if (kind == TransitionKind.filter) return none;
  (int, double) fx(int mask, double depth) => (mask, autoFxDepth(depth, level));
  // The gentle levels lift the lows off the old track and nothing more.
  if (level <= 3) return t < 0.5 ? none : fx(hipass, (t - 0.5) * 2 * 0.6);
  // Keys or tempos that fight: wash the old track away so they do not collide.
  if (clash) {
    if (t < 0.3) return none;
    return t >= 0.75 && level >= 7 ? fx(reverb | spiral, 0.5) : fx(reverb, 0.45);
  }
  final fast = bpm >= 150;
  if (kind == TransitionKind.cut) return t < 0.5 ? none : (level >= 7 ? fx(roll, 0.6) : fx(echo, 0.45));
  if (kind == TransitionKind.smooth && seconds >= 16 && !fast) {
    // Long blend: lift the lows off the old track, then leave it in the room.
    if (t < 0.5) return none;
    final depth = (t - 0.5) * 2 * 0.6;
    return t < 0.88 ? fx(hipass, depth) : fx(hipass | reverb, depth);
  }
  // Quick swap: echo the last of the old track out.
  return t < 0.72 ? none : fx(fast ? echo : dub, 0.45);
}

/// How deep an effect goes at [level]; 7 is the usual depth.
double autoFxDepth(double usual, int level) => (usual * (0.3 + level * 0.1)).clamp(0.0, 0.85).toDouble();
