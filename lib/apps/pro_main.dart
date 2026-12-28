import 'package:sidedeck/main.dart';

/// BeatDeck Pro: the decks and mixer as an app of its own.
///
/// Build it with:
///   flutter build apk -t lib/apps/pro_main.dart --android-project-arg=appId=com.benclift.beatdeck.pro --android-project-arg=appName="BeatDeck Pro"
Future<void> main() => runBeatDeck(booth: false);
