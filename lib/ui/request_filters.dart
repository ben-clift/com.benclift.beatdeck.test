import 'package:flutter/material.dart';
import 'package:sidedeck/suggest/genre_families.dart';
import 'package:sidedeck/suggest/genres.dart';

/// Scenes you can ask for by place.
const requestPlaces = [
  'Amsterdam', 'Atlanta', 'Barcelona', 'Berlin', 'Bristol', 'Bucharest', 'Chicago', 'Cologne', 'Detroit', 'Frankfurt',
  'Glasgow', 'Goa', 'Ibiza', 'Jamaica', 'Johannesburg', 'Kingston', 'Lagos', 'Leeds', 'Lisbon', 'London', 'Los Angeles',
  'Manchester', 'Melbourne', 'Miami', 'Milan', 'Naples', 'New Jersey', 'New York', 'Paris', 'Philadelphia', 'Rio',
  'Rome', 'San Francisco', 'Sheffield', 'Stockholm', 'Sydney', 'Tbilisi', 'Tokyo', 'Toronto', 'Vienna',
];

const _places = 'Places';

/// The short list in the drop-down: the families, then places.
final List<String> requestChoices = [for (final f in simpleFamilies) f.$1, _places];

/// The styles inside a family.
List<String> requestStyles(String family) => family == _places
    ? requestPlaces
    : ({for (final g in genreGroups) for (final i in g.$2) if (simpleFamilyOf(i.name) == family) i.name}.toList()..sort());

/// The words to search for what is in the genre box.
String requestQuery(String text) {
  final t = text.trim();
  if (t == _places) return '';
  for (final f in simpleFamilies) {
    if (f.$1 == t) return f.$2;
  }
  return t;
}

/// "More of" buttons: what you see, and the words searched for.
const requestMoods = <String, String>{
  'Techier': 'tech',
  'More vocals': 'vocal',
  'Less vocals': 'instrumental',
  'Happier': 'happy',
  'Darker': 'dark',
  'More banging': 'banging',
  'Heavier': 'heavy',
  'Lighter': 'light',
  'No 4/4': 'broken beat',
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

/// What to ask for besides an artist: a genre or place (picked from the list
/// or typed) and a tempo.
class RequestFilters extends StatefulWidget {
  const RequestFilters({super.key, required this.genre, required this.bpm, required this.moods});

  /// The "more of" buttons that are on (labels from [requestMoods]).
  final Set<String> moods;

  final TextEditingController genre;

  /// The tempo from and to; null means any.
  final ValueNotifier<RangeValues?> bpm;

  @override
  State<RequestFilters> createState() => _RequestFiltersState();
}

class _RequestFiltersState extends State<RequestFilters> {
  /// The family whose styles are showing under the box.
  String? _family;

  @override
  void initState() {
    super.initState();
    final t = widget.genre.text.trim();
    if (t.isEmpty) return;
    _family = requestChoices.contains(t) ? t : (requestPlaces.contains(t) ? _places : simpleFamilyOf(t));
  }

  @override
  Widget build(BuildContext context) {
    final bpm = widget.bpm.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(
        builder: (context, box) => DropdownMenu<String>(
          controller: widget.genre,
          width: box.maxWidth,
          menuHeight: 320,
          label: const Text('Genre or place (pick or type)'),
          enableFilter: false,
          enableSearch: false,
          requestFocusOnTap: true,
          onSelected: (v) => setState(() => _family = v),
          dropdownMenuEntries: [for (final c in requestChoices) DropdownMenuEntry(value: c, label: c)],
        ),
      ),
      if (_family != null) ...[
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 96),
          child: SingleChildScrollView(
            child: Wrap(spacing: 6, children: [
              for (final style in requestStyles(_family!))
                ChoiceChip(
                  label: Text(style),
                  selected: widget.genre.text == style,
                  // Tap again to go back to the whole family.
                  onSelected: (on) => setState(() => widget.genre.text = on ? style : _family!),
                ),
            ]),
          ),
        ),
      ],
      const SizedBox(height: 8),
      // Closed until wanted, then all of them at once: no small scrolling strip.
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        shape: const Border(),
        collapsedShape: const Border(),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text(widget.moods.isEmpty ? 'More of…' : 'More of: ${widget.moods.join(', ')}',
            maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        children: [
          Wrap(spacing: 6, children: [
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
                  if (m == 'Lighter') widget.moods.remove('Heavier');
                  if (m == 'Heavier') widget.moods.remove('Lighter');
                  widget.moods.add(m);
                }),
              ),
          ]),
        ],
      ),
      Row(children: [
        Text(bpm == null ? 'BPM: any' : 'BPM: ${bpm.start.round()} to ${bpm.end.round()}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const Spacer(),
        TextButton(onPressed: bpm == null ? null : () => setState(() => widget.bpm.value = null), child: const Text('Any')),
      ]),
      // One handle for "from", one for "to".
      RangeSlider(
        min: 60,
        max: 200,
        divisions: 140,
        values: bpm ?? const RangeValues(60, 200),
        labels: RangeLabels('${(bpm?.start ?? 60).round()}', '${(bpm?.end ?? 200).round()}'),
        onChanged: (v) => setState(() => widget.bpm.value = v),
      ),
    ]);
  }
}
