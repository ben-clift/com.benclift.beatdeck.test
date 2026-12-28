import 'package:sidedeck/main.dart';

/// BeatDeck Booth: the simple one-screen DJ as an app of its own.
///
/// Build it with:
///   flutter build apk -t lib/apps/booth_main.dart --android-project-arg=appId=com.benclift.beatdeck.booth --android-project-arg=appName="BeatDeck Booth"
Future<void> main() => runBeatDeck(booth: true);
