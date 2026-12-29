/// The order group for one download: backups, then disliked, then anything
/// already heard or a few days old, and last the new ones not yet played.
int recycleTier({required bool backup, required bool disliked, required int plays, required Duration age}) {
  if (backup) return 0;
  if (disliked) return 1;
  return plays == 0 && age < const Duration(days: 3) ? 3 : 2;
}

/// Which downloads go first when the phone needs room: backup tracks, then
/// disliked ones, then tracks from the genres you play least, and within a
/// genre the least played, oldest first.
List<String> recycleOrder(
    List<({String path, String genre, int plays, int modifiedMs, int tier})> tracks) {
  final genrePlays = <String, int>{};
  for (final t in tracks) {
    genrePlays[t.genre] = (genrePlays[t.genre] ?? 0) + t.plays;
  }
  final sorted = [...tracks]..sort((a, b) {
      if (a.tier != b.tier) return a.tier.compareTo(b.tier);
      final g = genrePlays[a.genre]!.compareTo(genrePlays[b.genre]!);
      if (g != 0) return g;
      // Keep one genre together when two have been played the same amount.
      final name = a.genre.compareTo(b.genre);
      if (name != 0) return name;
      if (a.plays != b.plays) return a.plays.compareTo(b.plays);
      return a.modifiedMs.compareTo(b.modifiedMs);
    });
  return [for (final t in sorted) t.path];
}
