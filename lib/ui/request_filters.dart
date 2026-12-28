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

/// What to ask for besides an artist: a genre or place (picked from the list
/// or typed) and a tempo.
class RequestFilters extends StatefulWidget {
  const RequestFilters({super.key, required this.genre, required this.bpm});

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
      const SizedBox(height: 4),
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
