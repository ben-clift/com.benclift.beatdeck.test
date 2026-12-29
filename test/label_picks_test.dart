import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/label_picks.dart';

void main() {
  test('label artists come most released first', () {
    LabelTrack t(String a, String n) => (artist: a, title: n, date: '2026');
    expect(LabelPicks.artistsOf([t('B', '1'), t('A', '2'), t('C', '3'), t('C', '4'), t('Various Artists', '5')]), ['C', 'A', 'B']);
  });
}
