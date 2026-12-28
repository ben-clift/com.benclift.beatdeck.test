import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simple mode (the default in the friends build): one screen, pick a vibe,
/// tap Start. Pro mode is the full BeatDeck.
class AppMode {
  static final ValueNotifier<bool> simple = ValueNotifier<bool>(true);

  /// True in the BeatDeck Booth and BeatDeck Pro apps, which are one mode
  /// only and offer no switch.
  static bool fixed = false;

  static Future<void> load() async {
    try {
      if (!fixed) simple.value = (await SharedPreferences.getInstance()).getBool('simple_mode_v1') ?? true;
    } catch (_) {}
    if (!_watching) {
      _watching = true;
      FocusManager.instance.addListener(_onFocus);
    }
    applyOrientation();
  }

  static bool _watching = false;
  static bool _typing = false;
  static int _holds = 0;

  /// Anywhere a text box has the keyboard, the screen turns portrait.
  static void _onFocus() {
    final c = FocusManager.instance.primaryFocus?.context;
    final typing = c != null && (c.widget is EditableText || c.findAncestorWidgetOfExactType<EditableText>() != null);
    if (typing == _typing) return;
    _typing = typing;
    applyOrientation();
  }

  /// A screen that stays portrait while it is open calls [hold], then [release].
  static void hold() {
    _holds++;
    applyOrientation();
  }

  static void release() {
    _holds--;
    applyOrientation();
  }

  static Future<void> set(bool v) async {
    simple.value = v;
    applyOrientation();
    try {
      await (await SharedPreferences.getInstance()).setBool('simple_mode_v1', v);
    } catch (_) {}
  }

  static void applyOrientation() {
    // Only the Pro decks are landscape.
    SystemChrome.setPreferredOrientations(simple.value || _typing || _holds > 0
        ? const [DeviceOrientation.portraitUp]
        : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }
}
