import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/soulseek/recycle_order.dart';

void main() {
  test('a new download not yet played is cleared last', () {
    expect(recycleTier(backup: false, disliked: false, plays: 0, age: const Duration(days: 1)), 3);
    expect(recycleTier(backup: false, disliked: false, plays: 0, age: const Duration(days: 4)), 2);
    expect(recycleTier(backup: false, disliked: false, plays: 2, age: const Duration(days: 1)), 2);
  });

  test('least played genre goes first, then least played tracks', () {
    ({String path, String genre, int plays, int modifiedMs, int tier}) t(String p, String g, int n, [int tier = 2]) =>
        (path: p, genre: g, plays: n, modifiedMs: 0, tier: tier);
    expect(
        recycleOrder([t('house5', 'house', 5), t('rock1', 'bands', 1), t('house0', 'house', 0), t('rock0', 'bands', 0), t('disliked', 'house', 9, 1)]),
        ['disliked', 'rock0', 'rock1', 'house0', 'house5']);
  });
}
