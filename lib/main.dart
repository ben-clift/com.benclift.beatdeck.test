import 'package:flutter/material.dart';
import 'package:sidedeck/debug/debug_log.dart';
import 'package:sidedeck/state/app_mode.dart';
import 'package:sidedeck/theme/sidedeck_theme.dart';
import 'package:sidedeck/theme/theme_settings.dart';
import 'package:sidedeck/ui/home_page.dart';
import 'package:sidedeck/ui/live_trace.dart';
import 'package:sidedeck/ui/splash.dart';

/// BeatDeck Friends, with both modes. BeatDeck Booth and BeatDeck Pro start
/// in lib/apps/ and pass [booth] to hold one mode.
Future<void> main() => runBeatDeck();

Future<void> runBeatDeck({bool? booth}) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (booth != null) {
    AppMode.fixed = true;
    AppMode.simple.value = booth;
  }
  logScreenErrors();
  await ThemeSettings.instance.load();
  runApp(const SideDeckApp());
}

/// Puts screen errors in the log, so a page that will not open says why.
void logScreenErrors() {
  var last = '';
  void note(Object error, StackTrace? stack) {
    final what = '$error'.split('\n').first;
    // Downloads dropping their connections is normal, not a screen fault.
    if (what.startsWith('SocketException')) return;
    if (what == last) return; // the same fault can repeat on every frame
    last = what;
    final where = '${stack ?? ''}'.split('\n').where((l) => l.contains('package:sidedeck')).take(3).join(' | ');
    DebugLog.fail('screen', '$what $where');
  }

  final show = FlutterError.onError;
  FlutterError.onError = (d) {
    note(d.exception, d.stack);
    show?.call(d);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (e, s) {
    note(e, s);
    return false;
  };
}

class SideDeckApp extends StatelessWidget {
  const SideDeckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeSettings.instance,
      builder: (context, _) => MaterialApp(
        title: 'SideDeck',
        debugShowCheckedModeBanner: false,
        theme: SideDeckTheme.dark(),
        builder: (context, child) => Stack(
          children: [
            const Positioned.fill(child: ThemeBackground()),
            if (child != null) child,
            const LiveTrace(),
          ],
        ),
        home: const SplashGate(child: HomePage()),
      ),
    );
  }
}
