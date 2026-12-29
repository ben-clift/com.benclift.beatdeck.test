/// DJs to try for the genres picked on the front page: (well known, more
/// underground) for each.
const _djs = <String, (List<String>, List<String>)>{
  'House': (['Dom Dolla', 'MK', 'Fisher'], ['Kerri Chandler', 'Move D', 'Moodymann']),
  'Burning Man house': (['Anyma', 'Ben Böhmer', 'Rüfüs Du Sol'], ['Lee Burridge', 'Sébastien Léger', 'Bedouin']),
  '2000s house': (['Armand Van Helden', 'Bob Sinclar'], ['Erol Alkan', 'Tiga']),
  'Minimal': (['Richie Hawtin'], ['Ricardo Villalobos', 'Raresh', 'Zip']),
  'US house': (['Todd Terry', 'Louie Vega'], ['Derrick Carter', 'Mark Farina']),
  'Garage': (['DJ EZ', 'Sammy Virji'], ['Conducta', 'Zed Bias']),
  'Techno': (['Charlotte de Witte', 'Adam Beyer'], ['Jeff Mills', 'Ben Klock', 'DVS1']),
  'Hard techno': (['Sara Landry', 'Nico Moreno'], ['I Hate Models', 'Perc']),
  'Trance': (['Armin van Buuren', 'Tiësto'], ['John 00 Fleming', 'Solarstone']),
  'Psytrance': (['Vini Vici', 'Astrix'], ['Ace Ventura', 'Tristan']),
  'Drum & bass': (['Andy C', 'Hedex'], ['Calibre', 'DJ Marky']),
  'Jungle': (['Nia Archives', 'Congo Natty'], ['Tim Reaper', 'Sherelle']),
  'Breaks': (['Fatboy Slim', 'Krafty Kuts'], ['Adam Freeland', 'Lee Coombs']),
  'Dubstep & grime': (['Skream', 'Benga'], ['Mala', 'Youngsta']),
  'Electro': (['Helena Hauff'], ['DJ Stingray', 'DMX Krew']),
  'Disco & funk': (['Purple Disco Machine'], ['Dimitri From Paris', 'Horse Meat Disco']),
  'Hip hop': (['DJ Jazzy Jeff', 'DJ Premier'], ['J Rocc', 'Peanut Butter Wolf']),
  'Soul & R&B': (['Trevor Nelson'], ['Questlove', 'Gilles Peterson']),
  'Northern soul': (['Richard Searling'], ['Ady Croasdell', 'Butch']),
  'Reggae & dub': (['David Rodigan'], ['Channel One', 'Adrian Sherwood']),
  'Afrobeats': (['Uncle Waffles', 'DJ Maphorisa'], ['Kampire', 'DJ Lag']),
  'Chill out': (['José Padilla'], ['Mixmaster Morris', 'Phil Mison']),
  'Downtempo': (['Bonobo', 'Thievery Corporation'], ['Nightmares on Wax', 'Kruder & Dorfmeister']),
  'Ambient': (['Brian Eno'], ['Mixmaster Morris', 'Donato Dozzy']),
  'Glitch': (['Aphex Twin'], ['Autechre', 'edIT']),
  'Jazz': (['Gilles Peterson'], ['Patrick Forge']),
};

/// Up to [want] names for the picked [styles], taking turns between them.
/// [scene]: 0 any, 1 mainstream, 2 underground.
List<String> suggestDjs(List<String> styles, {int scene = 0, int want = 6}) {
  final lists = <List<String>>[];
  for (final s in styles) {
    final d = _djs[s];
    if (d == null) continue;
    lists.add(switch (scene) {
      1 => d.$1,
      2 => d.$2,
      // Any scene: one well known, one underground, and so on.
      _ => [
          for (var i = 0; i < d.$1.length || i < d.$2.length; i++) ...[
            if (i < d.$1.length) d.$1[i],
            if (i < d.$2.length) d.$2[i],
          ],
        ],
    });
  }
  final out = <String>[];
  for (var i = 0; out.length < want && lists.any((l) => i < l.length); i++) {
    for (final l in lists) {
      if (i < l.length && out.length < want && !out.contains(l[i])) out.add(l[i]);
    }
  }
  return out;
}
