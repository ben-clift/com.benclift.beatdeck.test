import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/dj_lists.dart';

void main() {
  test('every front-page genre offers at least ten different names', () {
    for (final e in djLists.entries) {
      expect(e.value.toSet().length, greaterThanOrEqualTo(10), reason: e.key);
      expect(e.value.toSet().length, e.value.length, reason: e.key);
    }
    expect(djLists.length, 29);
  });
}
