import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/ui/tidy_name.dart';

void main() {
  test('file clutter goes from a track name', () {
    expect(tidyName('01-maya_jane_coles-colours.mp3'), 'Maya Jane Coles - Colours');
    expect(tidyName('McCulloch Ian - Mysterio - 04 - Honeydrip.mp3'), 'McCulloch Ian - Mysterio - 04 - Honeydrip');
    expect(tidyName('06 Late Night Rendezvous'), 'Late Night Rendezvous');
    expect(tidyName('08. Metrodome - ICJ.flac'), 'Metrodome - ICJ');
    expect(tidyName('Actin_ Tough (Original Mix) - 4A - 140'), 'Actin Tough (Original Mix)');
    expect(tidyName('Gregory Isaacs - Night Nurse', artist: 'Gregory Isaacs'), 'Night Nurse');
  });

  test('names that only look like clutter stay', () {
    expect(tidyName('99 Luftballons'), '99 Luftballons');
    expect(tidyName('311 - Amber'), '311 - Amber');
    expect(tidyName('50 Cent - In da Club'), '50 Cent - In da Club');
  });
}
