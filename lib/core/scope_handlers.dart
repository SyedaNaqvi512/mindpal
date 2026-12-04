import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../features/applock/services/app_lock_service.dart';
import '../features/learn/learn_language.dart';
import '../features/reminders/services/reminder_service.dart';
import '../features/widget/widget_bridge.dart';
import 'database/database_service.dart';
import 'motion/motion.dart';
import 'user_scope.dart';

/// Connects the per-account pieces to UserScope. Called once from main().
void registerScopeHandlers() {
  UserScope.register(DatabaseScopeHandler());
  UserScope.register(AppLockScopeHandler());
  UserScope.register(PrefsScopeHandler());
  UserScope.register(SettingsScopeHandler());
  UserScope.register(ReminderScopeHandler());
  UserScope.register(WidgetScopeHandler());
}

class DatabaseScopeHandler implements ScopeHandler {
  @override
  Future<bool> hasLegacy() async {
    try {
      return await DatabaseService.hasLegacy();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {
    await DatabaseService.switchTo(userId);
    if (adoptLegacy) await DatabaseService.adoptLegacy(userId);
  }

  @override
  Future<void> onLeave() => DatabaseService.switchTo(null);
}

class AppLockScopeHandler implements ScopeHandler {
  @override
  Future<bool> hasLegacy() => AppLockService.instance.hasLegacy();

  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) =>
      AppLockService.instance.switchUser(userId, adoptLegacy: adoptLegacy);

  @override
  Future<void> onLeave() async => AppLockService.instance.unload();
}

/// Settings kept in SharedPreferences that belong to one account.
class PrefsScopeHandler implements ScopeHandler {
  /// Saved before accounts existed under these names (or starting with them).
  static const legacyNames = ['reminder_on', 'reminder_minutes', 'quote_on', 'quote_minutes'];
  static const legacyPrefixes = ['suggestion_dismissed_'];

  @override
  Future<bool> hasLegacy() async => false;

  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {
    if (!adoptLegacy) return;
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      final isLegacy = !key.contains('__') &&
          (legacyNames.contains(key) || legacyPrefixes.any(key.startsWith));
      if (!isLegacy) continue;
      final value = prefs.get(key);
      final target = '${key}__$userId';
      if (prefs.containsKey(target)) continue;
      if (value is bool) {
        await prefs.setBool(target, value);
      } else if (value is int) {
        await prefs.setInt(target, value);
      } else if (value is String) {
        await prefs.setString(target, value);
      }
      await prefs.remove(key);
    }
  }

  @override
  Future<void> onLeave() async {}
}

class ReminderScopeHandler implements ScopeHandler {
  @override
  Future<bool> hasLegacy() async => false;

  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {
    // Planning the reminders must not slow the sign-in or the app start.
    unawaited(ReminderService.instance.reload().catchError((_) {}));
  }

  @override
  Future<void> onLeave() async {
    unawaited(ReminderService.instance.suspend().catchError((_) {}));
  }
}

class WidgetScopeHandler implements ScopeHandler {
  @override
  Future<bool> hasLegacy() async => false;

  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {}

  @override
  Future<void> onLeave() => WidgetBridge.instance.clear();
}

/// The person's own settings: theme, reduce motion and reading language. The
/// first account after the update keeps what the phone had (copied, so the
/// login screen still shows the last look); every other account starts fresh.
class SettingsScopeHandler implements ScopeHandler {
  static const names = ['theme', 'reduce_motion', 'learn_language'];

  @override
  Future<bool> hasLegacy() async => false;

  @override
  Future<void> onEnter(String userId, {required bool adoptLegacy}) async {
    final prefs = await SharedPreferences.getInstance();
    if (adoptLegacy) {
      for (final name in names) {
        final target = '${name}__$userId';
        final value = prefs.get(name);
        if (value == null || prefs.containsKey(target)) continue;
        if (value is bool) {
          await prefs.setBool(target, value);
        } else if (value is String) {
          await prefs.setString(target, value);
        }
      }
    }
    Motion.load(prefs);
    loadLearnLanguage(prefs);
  }

  @override
  Future<void> onLeave() async {
    final prefs = await SharedPreferences.getInstance();
    Motion.load(prefs);
    loadLearnLanguage(prefs);
  }
}
