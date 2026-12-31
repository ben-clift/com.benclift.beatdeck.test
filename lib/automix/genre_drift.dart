import 'dart:math' as math;

/// Genres that sit next to each other. Each pair is listed once and works both
/// ways. Band music links only to band music.
const _pairs = [
  ('house', 'deep house'), ('house', 'tech house'), ('house', 'disco'), ('house', 'progressive house'), ('house', 'uk garage'),
  ('deep house', 'microhouse'), ('tech house', 'minimal house'), ('tech house', 'techno'), ('minimal house', 'microhouse'),
  ('minimal house', 'minimal techno'), ('minimal techno', 'techno'), ('techno', 'electro'), ('techno', 'trance'),
  ('minimal techno', 'dub techno'), ('dub techno', 'dub'), ('progressive house', 'progressive trance'), ('progressive trance', 'trance'),
  ('trance', 'psytrance'), ('psytrance', 'goa trance'), ('electro', 'breakbeat'), ('breakbeat', 'big beat'), ('breakbeat', 'uk garage'),
  ('breakbeat', 'jungle'), ('jungle', 'drum and bass'), ('jungle', 'ragga'), ('drum and bass', 'liquid drum and bass'),
  ('uk garage', '2-step'), ('uk garage', 'speed garage'), ('2-step', 'dubstep'), ('dubstep', 'grime'), ('dubstep', 'uk dub'),
  ('uk dub', 'dub'), ('dub', 'reggae'), ('reggae', 'dancehall'), ('dancehall', 'ragga'), ('reggae', 'rocksteady'), ('rocksteady', 'ska'),
  ('disco', 'nu disco'), ('disco', 'funk'), ('funk', 'soul'), ('soul', 'northern soul'), ('soul', 'r&b'), ('funk', 'hip hop'),
  ('hip hop', 'boom bap'), ('hip hop', 'trip hop'), ('trip hop', 'downtempo'), ('downtempo', 'chillout'), ('chillout', 'ambient'),
  ('ambient', 'ambient techno'), ('ambient techno', 'dub techno'), ('glitch', 'idm'), ('idm', 'ambient'), ('jazz', 'acid jazz'),
  ('acid jazz', 'funk'), ('afrobeats', 'amapiano'), ('amapiano', 'deep house'),
  ('indie rock', 'rock'), ('indie rock', 'alternative'), ('rock', 'punk'), ('rock', 'metal'), ('alternative', 'post punk'),
  ('post punk', 'new wave'), ('post punk', 'goth'),
];

List<String> relatedGenres(String genre) {
  final g = genre.trim().toLowerCase();
  return [
    for (final (a, b) in _pairs)
      if (a == g) b else if (b == g) a,
  ];
}

/// Walks from genre to related genre, one step every [every] tracks, without
/// turning straight back.
class GenreDrift {
  GenreDrift(this.current, {this.every = 3, math.Random? random}) : _random = random ?? math.Random();

  String current;
  String? previous;
  final int every;
  final math.Random _random;
  int _played = 0;

  /// Call as each new track starts. The genres to play from when it is time to
  /// move (the one you are leaving and the next, so it overlaps), else null.
  List<String>? onTrack() {
    if (++_played < every) return null;
    _played = 0;
    var near = relatedGenres(current);
    final onward = [for (final n in near) if (n != previous) n];
    if (onward.isNotEmpty) near = onward;
    if (near.isEmpty) return null;
    previous = current;
    current = near[_random.nextInt(near.length)];
    return [previous!, current];
  }
}
