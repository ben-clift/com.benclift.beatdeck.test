import 'dart:io';
import 'dart:isolate';

import 'package:sidedeck/engine/track_analyzer.dart';
import 'package:sidedeck/mac/mac_sync.dart';

/// True when a file's first bytes are all zero: the space is there, the music
/// is not (a Mac placeholder, or a download that never filled in).
bool isBlankStart(List<int> head) => head.isNotEmpty && head.every((b) => b == 0);

/// Why the decks cannot read [path], in plain words, for the tempo report.
Future<String> openProblem(String path) async {
  final mac = MacSync.instance.isMac(path) ? ' (a Mac track)' : '';
  try {
    final file = File(path);
    if (!await file.exists()) return 'the file is gone$mac';
    if (MacSync.instance.isStub(path)) return 'still on your Mac, not fetched to the phone yet';
    final size = await file.length();
    if (size == 0) return 'the file is empty$mac';
    final reader = await file.open();
    final head = await reader.read(64);
    await reader.close();
    if (isBlankStart(head)) return 'the file is blank, with no music in it$mac';
    final (seconds, error) = await Isolate.run(() => (fileDurationSec(path), lastDecoderError()));
    if (seconds > 0) return 'it opens now, but was never read properly$mac';
    return '${error.isEmpty ? 'the decoder cannot open it' : error}$mac';
  } catch (e) {
    return 'the app cannot read it: $e';
  }
}
