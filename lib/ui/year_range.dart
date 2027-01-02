import 'package:flutter/material.dart';
import 'package:sidedeck/theme/theme_settings.dart';

/// Years from and to, both included. (0, 0) means any year.
typedef YearRange = (int, int);

const anyYears = (0, 0);

bool inYears(int year, YearRange r) => r == anyYears || (year >= r.$1 && year <= r.$2);

String yearsText(YearRange r) => r == anyYears ? 'Any year' : (r.$1 == r.$2 ? '${r.$1}' : '${r.$1} to ${r.$2}');

/// Shows the chosen years; tapping it opens a slider with a from and a to.
class YearRangeButton extends StatelessWidget {
  const YearRangeButton({super.key, required this.value, required this.onChanged});

  final YearRange value;
  final ValueChanged<YearRange> onChanged;

  static const _first = 1960;

  Future<void> _pick(BuildContext context) async {
    final last = DateTime.now().year;
    var r = value == anyYears ? RangeValues(last - 10, last.toDouble()) : RangeValues(value.$1.toDouble(), value.$2.toDouble());
    final got = await showModalBottomSheet<YearRange>(
      context: context,
      backgroundColor: ThemeSettings.instance.panel,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, set) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(yearsText((r.start.round(), r.end.round())), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              RangeSlider(
                min: _first.toDouble(),
                max: last.toDouble(),
                divisions: last - _first,
                values: r,
                labels: RangeLabels('${r.start.round()}', '${r.end.round()}'),
                onChanged: (v) => set(() => r = v),
              ),
              Row(children: [
                TextButton(onPressed: () => Navigator.pop(ctx, anyYears), child: const Text('Any year')),
                const Spacer(),
                FilledButton(onPressed: () => Navigator.pop(ctx, (r.start.round(), r.end.round())), child: const Text('Use these years')),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (got != null) onChanged(got);
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () => _pick(context),
        icon: const Icon(Icons.date_range, size: 18),
        label: Text(yearsText(value)),
      );
}
