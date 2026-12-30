import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/engine/open_problem.dart';

void main() {
  test('a file that starts with only zeros is blank', () {
    expect(isBlankStart(List.filled(64, 0)), isTrue);
    expect(isBlankStart([0x49, 0x44, 0x33, 0]), isFalse);
    expect(isBlankStart(const []), isFalse);
  });
}
