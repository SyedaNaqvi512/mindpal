import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../user_scope.dart';

/// The four themes plus System, which follows the phone (SRS FR-31).
enum ThemeChoice { lavenderDream, roseCream, skyMist, midnightLavender, system }

/// Set in main() after SharedPreferences has loaded.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPreferencesProvider must be overridden in main()'),
);

class ThemeController extends Notifier<ThemeChoice> {
  static const prefsKey = 'theme';

  @override
  ThemeChoice build() {
    // Each account has its own theme: reload when the account changes.
    void onAccountChanged() => state = _read();
    UserScope.changes.addListener(onAccountChanged);
    ref.onDispose(() => UserScope.changes.removeListener(onAccountChanged));
    return _read();
  }

  /// The signed-in account's theme (a new account starts with the default),
  /// or the last theme used on this phone while nobody is signed in.
  ThemeChoice _read() {
    final saved =
        ref.read(sharedPreferencesProvider).getString(UserScope.key(prefsKey));
    return ThemeChoice.values.firstWhere(
      (c) => c.name == saved,
      orElse: () => ThemeChoice.lavenderDream, // default theme
    );
  }

  Future<void> select(ThemeChoice choice) async {
    state = choice;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(UserScope.key(prefsKey), choice.name);
    // Also the phone-wide "last used", which the login screen shows.
    if (UserScope.currentId != null) await prefs.setString(prefsKey, choice.name);
  }
}

final themeControllerProvider =
    NotifierProvider<ThemeController, ThemeChoice>(ThemeController.new);