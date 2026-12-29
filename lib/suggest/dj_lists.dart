import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// At least ten DJs (or, for band music, artists) to choose from for every
/// genre on the front page, by its label.
const djLists = <String, List<String>>{
  'House': ['Kerri Chandler', 'Masters At Work', 'Frankie Knuckles', 'Larry Heard', 'Moodymann', 'Move D', 'Dom Dolla', 'MK', 'Fisher', 'Solardo', 'Mall Grab', 'Folamour', 'DJ Koze', 'Honey Dijon'],
  '2000s house': ['Armand Van Helden', 'Bob Sinclar', 'Erol Alkan', 'Tiga', 'Fedde le Grand', 'Axwell', 'Eric Prydz', 'Mylo', 'Martin Solveig', 'Benny Benassi', 'Steve Angello', 'Deep Dish', 'Roger Sanchez', 'Mark Knight'],
  'Minimal': ['Richie Hawtin', 'Ricardo Villalobos', 'Raresh', 'Zip', 'Rhadoo', 'Petre Inspirescu', 'Sonja Moonear', 'Margaret Dygas', 'Cassy', 'tINI', 'Luciano', 'Matthew Jonson', 'Robert Hood', 'Praslea'],
  'US house': ['Todd Terry', 'Louie Vega', 'Derrick Carter', 'Mark Farina', 'Kenny Dope', 'DJ Sneak', 'Doc Martin', 'Miguel Migs', 'DJ Pierre', 'Marshall Jefferson', 'Danny Tenaglia', 'Joe Claussell', 'Tony Humphries', 'Green Velvet'],
  'Garage': ['DJ EZ', 'Sammy Virji', 'Conducta', 'Zed Bias', 'Todd Edwards', 'MJ Cole', 'Wookie', 'Sunship', 'Artful Dodger', 'DJ Luck & MC Neat', 'Matt Jam Lamont', 'Interplanetary Criminal', 'Salute', 'El-B'],
  'Techno': ['Jeff Mills', 'Ben Klock', 'DVS1', 'Charlotte de Witte', 'Adam Beyer', 'Amelie Lens', 'Marcel Dettmann', 'Richie Hawtin', 'Surgeon', 'Helena Hauff', 'Kevin Saunderson', 'Derrick May', 'Juan Atkins', 'Nina Kraviz'],
  'Hard techno': ['Sara Landry', 'Nico Moreno', 'I Hate Models', 'Perc', 'Kobosil', '999999999', 'Klangkuenstler', 'Trym', 'SPFDJ', 'VTSS', 'Dax J', 'FJAAK', 'Nene H', 'Parfait'],
  'Trance': ['Armin van Buuren', 'Tiësto', 'John 00 Fleming', 'Solarstone', 'Paul van Dyk', 'Paul Oakenfold', 'Ferry Corsten', 'Above & Beyond', 'Aly & Fila', "John O'Callaghan", 'Sasha', 'John Digweed', 'Gareth Emery', 'Bryan Kearney'],
  'Psytrance': ['Vini Vici', 'Astrix', 'Ace Ventura', 'Tristan', 'Infected Mushroom', 'GMS', 'Ajja', 'Liquid Soul', 'Raja Ram', 'Captain Hook', 'Avalon', 'Goa Gil', 'Shpongle', 'Hallucinogen'],
  'Drum & bass': ['Andy C', 'Hedex', 'Calibre', 'DJ Marky', 'Goldie', 'LTJ Bukem', 'High Contrast', 'Netsky', 'Noisia', 'Friction', 'Dimension', 'Fabio', 'Grooverider', 'Sub Focus'],
  'Jungle': ['Nia Archives', 'Congo Natty', 'Tim Reaper', 'Sherelle', 'DJ Hype', 'Shy FX', 'Randall', 'Kenny Ken', 'Jumping Jack Frost', 'Remarc', "Dead Man's Chest", 'Kniteforce', 'Aphrodite', 'DJ Zinc'],
  'Breaks': ['Fatboy Slim', 'Krafty Kuts', 'Adam Freeland', 'Lee Coombs', 'Stanton Warriors', 'Plump DJs', 'Hybrid', 'Rennie Pilgrem', 'Freq Nasty', 'DJ Icey', 'Deekline', 'Ils', 'Evil Nine', 'Meat Katie'],
  'Dubstep & grime': ['Skream', 'Benga', 'Mala', 'Youngsta', 'Hatcha', 'Coki', 'Loefah', 'Kode9', 'N-Type', 'Joker', 'Plastician', 'DJ Slimzee', 'Logan Sama', 'Hijak'],
  'Electro': ['Helena Hauff', 'DJ Stingray', 'DMX Krew', 'Egyptian Lover', 'Drexciya', 'Dopplereffekt', 'Arpanet', 'Anthony Rother', 'I-f', 'Aux 88', 'Dynamik Bass System', 'Carl Finlow', 'Radioactive Man', "DJ Di'jital"],
  'Disco & funk': ['Purple Disco Machine', 'Dimitri From Paris', 'Horse Meat Disco', 'Larry Levan', 'Nicky Siano', 'David Mancuso', 'Joey Negro', 'Greg Wilson', 'DJ Harvey', 'Danny Krivit', 'Todd Terje', 'Yuksek', 'Folamour', 'Natasha Diggs'],
  'Hip hop': ['DJ Jazzy Jeff', 'DJ Premier', 'J Rocc', 'Peanut Butter Wolf', 'Pete Rock', 'DJ Shadow', 'Cut Chemist', 'Madlib', 'Kid Capri', 'DJ Spinna', 'Rob Swift', 'Grandmaster Flash', 'DJ Qbert', 'Just Blaze'],
  'Soul & R&B': ['Trevor Nelson', 'Questlove', 'Gilles Peterson', 'DJ Spinna', 'Jazzie B', 'Norman Jay', 'Craig Charles', 'Huey Morgan', 'Bobbito Garcia', 'Rich Medina', 'DJ Jazzy Jeff', 'Zakia Sewell', 'CJ Carlos', 'Mr Thing'],
  'Northern soul': ['Richard Searling', 'Ady Croasdell', 'Keb Darge', 'Ian Levine', 'Kev Roberts', 'Colin Curtis', 'Russ Winstanley', 'Butch', 'Ian Dewhirst', 'Guy Hennigan', 'Andy Smith', 'Soul Sam', 'Mick Smith', 'Ginger Taylor'],
  'Reggae & dub': ['David Rodigan', 'Channel One', 'Adrian Sherwood', 'Jah Shaka', 'Don Letts', 'King Tubby', 'Lee Scratch Perry', 'Scientist', 'Mad Professor', 'Iration Steppas', 'Aba Shanti-I', "Mungo's Hi Fi", 'Stone Love', 'Barry Myers'],
  'Afrobeats': ['Uncle Waffles', 'DJ Maphorisa', 'Kampire', 'DJ Lag', 'Kabza De Small', 'Black Coffee', 'DJ Spinall', 'DJ Neptune', 'Juls', 'Major League DJz', 'DBN Gogo', 'Culoe De Song', 'Da Capo', 'DJ Edu'],
  'Chill out': ['José Padilla', 'Mixmaster Morris', 'Phil Mison', 'Chris Coco', 'Pete Gooding', 'Bruno Lepretre', 'Jon Sa Trinxa', 'Lenny Ibizarre', 'Afterlife', 'Alex Kentucky', 'Tom Middleton', 'Nicola Cruz', 'Leo Mas', 'Ryan Lucas'],
  'Glitch': ['Aphex Twin', 'Autechre', 'edIT', 'Squarepusher', 'Prefuse 73', 'Venetian Snares', 'Clark', 'Alva Noto', 'Oval', 'Ryoji Ikeda', 'The Glitch Mob', 'Tipper', 'Flying Lotus', 'Ochre'],
  'Jazz': ['Gilles Peterson', 'Patrick Forge', 'Snowboy', 'Russ Dewbury', 'Bob Jones', 'Paul Murphy', 'Kevin Beadle', 'Mr. Scruff', 'Toshio Matsuura', 'DJ Food', 'Nicola Conte', 'Gerry Lyseight', 'Chris Bangs', 'Tina Edwards'],
  'Rock & indie': ['Steve Lamacq', 'John Peel', 'Zane Lowe', 'Arctic Monkeys', 'The Strokes', 'Radiohead', 'The Stone Roses', 'Pixies', 'Queens of the Stone Age', 'Tame Impala', 'The White Stripes', 'Foo Fighters', 'Fontaines D.C.', 'IDLES'],
  'Punk & metal': ['The Clash', 'Ramones', 'Sex Pistols', 'Black Flag', 'Dead Kennedys', 'Bad Brains', 'Metallica', 'Iron Maiden', 'Slayer', 'Black Sabbath', 'Turnstile', 'Rancid', 'Motörhead', 'Pantera'],
  'Goth & post-punk': ['Joy Division', 'Siouxsie and the Banshees', 'The Cure', 'Bauhaus', 'The Sisters of Mercy', 'Killing Joke', 'Gang of Four', 'Cocteau Twins', 'Depeche Mode', 'New Order', 'She Past Away', 'Lebanon Hanover', 'Molchat Doma', 'Boy Harsher'],
  'Downtempo': ['Bonobo', 'Thievery Corporation', 'Nightmares on Wax', 'Kruder & Dorfmeister', 'Tycho', 'Emancipator', 'Quantic', 'DJ Krush', 'Morcheeba', 'Massive Attack', 'Zero 7', 'Boozoo Bajou', 'Nickodemus', 'Nicola Cruz'],
  'Ambient': ['Brian Eno', 'Mixmaster Morris', 'Donato Dozzy', 'Biosphere', 'Aphex Twin', 'Tim Hecker', 'Stars of the Lid', 'Global Communication', 'The Orb', 'Pete Namlook', 'William Basinski', 'Hiroshi Yoshimura', 'GAS', 'Alessandro Cortini'],
  'Burning Man house': ['Lee Burridge', 'Sébastien Léger', 'Bedouin', 'Ben Böhmer', 'Rüfüs Du Sol', 'Anyma', 'Carl Cox', 'Monolink', 'Lane 8', 'Yotto', 'WhoMadeWho', 'Jan Blomqvist', 'Be Svendsen', 'Nicola Cruz'],
};

/// Artists the MusicBrainz database tags with a sub-genre, so niche styles get
/// real names too. Looked up at most once a week.
Future<List<String>> artistsTagged(String subGenre) async {
  final key = 'sub_djs|${subGenre.toLowerCase()}';
  final prefs = await SharedPreferences.getInstance();
  List<String>? old;
  try {
    final hit = jsonDecode(prefs.getString(key) ?? '') as Map;
    old = (hit['v'] as List).cast<String>();
    if (DateTime.now().millisecondsSinceEpoch - (hit['at'] as num) < const Duration(days: 7).inMilliseconds) return old;
  } catch (_) {}
  try {
    final url = Uri.https('musicbrainz.org', '/ws/2/artist/', {'query': 'tag:"${subGenre.replaceAll('"', '')}"', 'fmt': 'json', 'limit': '40'});
    Future<http.Response> ask() =>
        http.get(url, headers: const {'User-Agent': 'BeatDeck/1.0 (personal DJ app)'}).timeout(const Duration(seconds: 20));
    var r = await ask();
    // It answers "busy" now and then: wait a moment and ask again.
    for (var i = 1; i < 3 && r.statusCode == 503; i++) {
      await Future<void>.delayed(Duration(seconds: 2 * i));
      r = await ask();
    }
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final names = [
      for (final a in (jsonDecode(utf8.decode(r.bodyBytes))['artists'] as List))
        if ((a as Map)['name'] != 'Various Artists') '${a['name']}',
    ].toSet().toList();
    await prefs.setString(key, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'v': names}));
    return names;
  } catch (_) {
    return old ?? const [];
  }
}
