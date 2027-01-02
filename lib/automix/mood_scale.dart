/// The front page's mood slider: 0 is sleep, 100 is epic. It moves the tempo
/// and how hard the music hits inside the genres picked.
class MoodScale {
  static String name(int v) {
    const steps = [(15, 'Sleep'), (30, 'Dreamy'), (45, 'Chill'), (60, 'Groove'), (75, 'Lift'), (89, 'Peak')];
    for (final s in steps) {
      if (v <= s.$1) return s.$2;
    }
    return 'Epic';
  }

  /// Dance music is no good to fall asleep to: at the bottom of the scale
  /// these are played instead of the picked genres.
  static const sleepGenres = ['ambient', 'ambient house', 'chillout'];
  static bool asleep(int v) => v >= 0 && v <= 15;

  /// The tempo window for mood [v], from the genres' own [lo] to [hi].
  static (double, double) tempo(int v, double lo, double hi) {
    if (asleep(v)) return (60, 100);
    if (hi <= lo) {
      lo = 100;
      hi = 130;
    }
    final wide = hi - lo;
    if (v < 50) {
      final down = (50 - v) / 34; // 0 in the middle, 1 just above sleep
      return (lo - 12 * down, hi - wide * 0.65 * down);
    }
    final up = (v - 50) / 50;
    return (lo + wide * 0.65 * up, hi + 6 * up);
  }

  /// 0 (leave it) to 3 (the hardest hitting first).
  static int intensity(int v) => v <= 60 ? 0 : (v <= 75 ? 1 : (v <= 89 ? 2 : 3));

  /// Words that favour a found track when its name has one.
  static List<String> words(int v) {
    if (v < 0) return const [];
    if (v <= 30) return const ['ambient', 'dream', 'sleep', 'calm'];
    if (v <= 45) return const ['chill', 'mellow', 'deep'];
    if (v >= 90) return const ['epic', 'anthem', 'euphori'];
    if (v > 75) return const ['anthem', 'peak', 'uplift'];
    return const [];
  }
}
