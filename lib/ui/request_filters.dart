import 'package:flutter/material.dart';
import 'package:sidedeck/suggest/genres.dart';

/// Scenes you can ask for by place.
const requestPlaces = [
  'Amsterdam', 'Atlanta', 'Barcelona', 'Berlin', 'Bristol', 'Bucharest', 'Chicago', 'Cologne', 'Detroit', 'Frankfurt',
  'Glasgow', 'Goa', 'Ibiza', 'Jamaica', 'Johannesburg', 'Kingston', 'Lagos', 'Leeds', 'Lisbon', 'London', 'Los Angeles',
  'Manchester', 'Melbourne', 'Miami', 'Milan', 'Naples', 'New Jersey', 'New York', 'Paris', 'Philadelphia', 'Rio',
  'Rome', 'San Francisco', 'Sheffield', 'Stockholm', 'Sydney', 'Tbilisi', 'Tokyo', 'Toronto', 'Vienna',
];

/// Every genre the app knows, then every place, each once.
final List<String> requestChoices = [
  ...({for (final g in genreGroups) for (final i in g.$2) i.name}.toList()..sort()),
  ...requestPlaces,
];

/// "More of" buttons: what you see, and the words searched for.
const requestMoods = <String, String>{
  'Techier': 'tech',
  'More vocals': 'vocal',
  'Less vocals': 'instrumental',
  'Happier': 'happy',
  'Darker': 'dark',
  'More banging': 'banging',
  'Heavier': 'heavy',
  'Harder': 'hard',
  'Deeper': 'deep',
  'More floating': 'atmospheric',
  'More lush': 'lush',
  'Dreamy': 'dreamy',
  'Melodic': 'melodic',
  'Uplifting': 'uplifting',
  'Euphoric': 'euphoric',
  'Groovier': 'groove',
  'Funkier': 'funky',
  'Bouncier': 'bouncy',
  'Hypnotic': 'hypnotic',
  'Stripped back': 'minimal',
  'Dubby': 'dub',
  'Acid': 'acid',
  'Less acid': '', // no search word: acid tracks are left out
  'Soulful': 'soulful',
  'Jazzy': 'jazzy',
  'Tribal': 'tribal',
  'Latin': 'latin',
  'Piano': 'piano',
  'Old skool': 'old skool',
  'Chilled': 'chill',
};

/// A lean for the next track: words to search with, words to leave out, and
/// how far to move the tempo.
class RequestMood {
  const RequestMood(this.label, {this.words = '', this.avoid = const [], this.bpm = 0});
  final String label;
  final String words;
  final List<String> avoid;
  final double bpm;
}

const requestMoods = [
  RequestMood('More techy', words: 'tech'),
  RequestMood('More vocals', words: 'vocal'),
  RequestMood('Less vocals', words: 'instrumental dub', avoid: ['vocal', 'feat', 'acapella']),
  RequestMood('Happier', words: 'happy uplifting'),
  RequestMood('Darker', words: 'dark'),
  RequestMood('More banging', words: 'peak time banger', bpm: 3),
  RequestMood('Heavier', words: 'heavy bass', bpm: 2),
  RequestMood('More chilled', words: 'chilled', bpm: -4),
  RequestMood('More floating', words: 'floating hypnotic', bpm: -2),
  RequestMood('More lush', words: 'lush pads'),
  RequestMood('More acid', words: 'acid'),
  RequestMood('Less acid', avoid: ['acid', '303']),
  RequestMood('Deeper', words: 'deep', bpm: -2),
  RequestMood('Funkier', words: 'funky'),
  RequestMood('Groovier', words: 'groovy'),
  RequestMood('More melodic', words: 'melodic'),
  RequestMood('More minimal', words: 'minimal'),
  RequestMood('More soulful', words: 'soulful'),
  RequestMood('More euphoric', words: 'euphoric anthem', bpm: 2),
  RequestMood('More percussive', words: 'percussion tribal'),
  RequestMood('More raw', words: 'raw'),
  RequestMood('More latin', words: 'latin'),
  RequestMood('More old school', words: 'classic old school'),
];

/// What to ask for besides an artist: a genre or place (picked from the list
/// or typed) and a tempo.
class RequestFilters extends StatefulWidget {
  const RequestFilters({super.key, required this.genre, required this.bpm, required this.moods});

  /// The "more of" buttons that are on (labels from [requestMoods]).
  final Set<String> moods;

  final TextEditingController genre;

  /// Null means any tempo.
  final ValueNotifier<double?> bpm;

  @override
  State<RequestFilters> createState() => _RequestFiltersState();
}

class _RequestFiltersState extends State<RequestFilters> {
  @override
  Widget build(BuildContext context) {
    final bpm = widget.bpm.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(
        builder: (context, box) => DropdownMenu<String>(
          controller: widget.genre,
          width: box.maxWidth,
          menuHeight: 260,
          label: const Text('Genre or place (pick or type)'),
          enableFilter: true,
          requestFocusOnTap: true,
          dropdownMenuEntries: [for (final c in requestChoices) DropdownMenuEntry(value: c, label: c)],
        ),
      ),
      const SizedBox(height: 8),
      const Text('More of…', style: TextStyle(fontWeight: FontWeight.w700)),
      SizedBox(
        height: 120,
        child: SingleChildScrollView(
          child: Wrap(spacing: 6, children: [
            for (final m in requestMoods.keys)
              FilterChip(
                label: Text(m),
                selected: widget.moods.contains(m),
                onSelected: (on) => setState(() {
                  if (!on) {
                    widget.moods.remove(m);
                    return;
                  }
                  // More and less vocals cannot both be on.
                  if (m == 'More vocals') widget.moods.remove('Less vocals');
                  if (m == 'Less vocals') widget.moods.remove('More vocals');
                  if (m == 'Acid') widget.moods.remove('Less acid');
                  if (m == 'Less acid') widget.moods.remove('Acid');
                  widget.moods.add(m);
                }),
              ),
          ]),
        ),
      ),
      Row(children: [
        Text(bpm == null ? 'BPM: any' : 'BPM: ${bpm.round()}', style: const TextStyle(fontWeight: FontWeight.w700)),
        Expanded(
          child: Slider(
            min: 60,
            max: 200,
            divisions: 140,
            value: bpm ?? 125,
            label: '${(bpm ?? 125).round()}',
            onChanged: (v) => setState(() => widget.bpm.value = v),
          ),
        ),
        TextButton(onPressed: bpm == null ? null : () => setState(() => widget.bpm.value = null), child: const Text('Any')),
      ]),
    ]);
  }
}
