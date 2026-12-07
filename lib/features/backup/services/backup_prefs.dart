import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/motion/motion.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/user_scope.dart';
import '../../learn/learn_language.dart';

/// The few personal settings that travel with a backup: theme, reduce motion and
/// the Learn language. They are saved per account, so they are read and written
/// under the signed-in account's keys.
class BackupPrefs {
  BackupPrefs({
    Future<SharedPreferences> Function()? prefs,
    String Function(String base)? keyOf,
    bool Function()? hasAccount,
    VoidCallback? onApplied,
  })  : _prefs = prefs ?? SharedPreferences.getInstance,
        _keyOf = keyOf ?? UserScope.key,
        _hasAccount = hasAccount ?? (() => UserScope.currentId != null),
        _onApplied = onApplied ?? _reloadApp;

  final Future<SharedPreferences> Function() _prefs;
  final String Function(String base) _keyOf;
  final bool Function() _hasAccount;
  final VoidCallback _onApplied;

  static const names = ['theme', 'reduce_motion', 'learn_language'];

  Future<Map<String, String>> read() async {
    final prefs = await _prefs();
    final out = <String, String>{};
    final theme = prefs.getString(_keyOf('theme'));
    if (_validTheme(theme)) out['theme'] = theme!;
    final reduce = prefs.getBool(_keyOf('reduce_motion'));
    if (reduce != null) out['reduce_motion'] = '$reduce';
    final lang = prefs.getString(_keyOf('learn_language'));
    if (lang == 'en' || lang == 'ur') out['learn_language'] = lang!;
    return out;
  }

  /// Writes the settings of a restored backup. Values this version does not know
  /// are ignored.
  Future<void> apply(Map<String, String> values) async {
    final prefs = await _prefs();
    var changed = false;

    Future<void> setString(String name, String value) async {
      await prefs.setString(_keyOf(name), value);
      if (_hasAccount()) await prefs.setString(name, value);
      changed = true;
    }

    final theme = values['theme'];
    if (_validTheme(theme)) await setString('theme', theme!);

    final reduce = values['reduce_motion'];
    if (reduce == 'true' || reduce == 'false') {
      final v = reduce == 'true';
      await prefs.setBool(_keyOf('reduce_motion'), v);
      if (_hasAccount()) await prefs.setBool('reduce_motion', v);
      changed = true;
    }

    final lang = values['learn_language'];
    if (lang == 'en' || lang == 'ur') await setString('learn_language', lang!);

    if (changed) _onApplied();
  }

  static bool _validTheme(String? v) =>
      v != null && ThemeChoice.values.any((c) => c.name == v);

  // Tell the running app to read its settings again.
  static void _reloadApp() {
    SharedPreferences.getInstance().then((prefs) {
      Motion.load(prefs);
      loadLearnLanguage(prefs);
      UserScope.changes.value++;
    });
  }
}
