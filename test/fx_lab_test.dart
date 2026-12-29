import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/state/dj_controller.dart';
import 'package:sidedeck/ui/fx_lab_view.dart';

void main() {
  test('every effect has exactly one pad', () {
    final pads = [for (final f in FxLabView.families) ...f.$3]..sort();
    expect(pads, [for (var i = 0; i < DjController.fxNames.length; i++) i]);
  });
}
