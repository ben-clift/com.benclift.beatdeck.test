import 'package:sidedeck/automix/transition_style.dart';

/// Which effects Auto FX puts on the leaving track [t] of the way through a
/// mix (0 to 1), as a mask of pad numbers (see DjController.fxNames), and how
/// deep. (0, 0) is none.
(int, double) autoFxMove({
  required TransitionKind kind,
  required double bpm,
  required double seconds,
  required bool clash,
  required double t,
}) {
  const echo = 1 << 0, reverb = 1 << 1, roll = 1 << 7, hipass = 1 << 8, dub = 1 << 10, spiral = 1 << 11;
  const none = (0, 0.0);
  if (t >= 0.98) return none;
  // The filter style already sweeps both tracks.
  if (kind == TransitionKind.filter) return none;
  // Keys or tempos that fight: wash the old track away so they do not collide.
  if (clash) {
    if (t < 0.3) return none;
    return t < 0.75 ? (reverb, 0.45) : (reverb | spiral, 0.5);
  }
  final fast = bpm >= 150;
  if (kind == TransitionKind.cut) return t < 0.5 ? none : (roll, 0.6);
  if (kind == TransitionKind.smooth && seconds >= 16 && !fast) {
    // Long blend: lift the lows off the old track, then leave it in the room.
    if (t < 0.5) return none;
    final depth = ((t - 0.5) * 2 * 0.6).clamp(0.0, 0.6).toDouble();
    return t < 0.88 ? (hipass, depth) : (hipass | reverb, depth);
  }
  // Quick swap: echo the last of the old track out.
  return t < 0.72 ? none : (fast ? echo : dub, 0.45);
}
