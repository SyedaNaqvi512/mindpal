import 'package:flutter/foundation.dart';

import 'key_value_store.dart';

/// Which account's data this phone is working with right now.
///
/// The journal lives only on the phone, so every account gets its own space:
/// its own encrypted database and key, its own PIN and fingerprint choice, its
/// own reminders. Signing out closes that space (nothing is deleted); signing in
/// opens the space of the account that signed in. Two accounts on one phone
/// never see each other's data.
///
/// Settings of the person (theme, reading language, reduce motion) are saved per
/// account too. Only what belongs to the phone itself (onboarding seen) is shared.
class UserScope {
  UserScope._();

  static const _kCurrent = 'mindpal_current_user';

  static String? _id;

  /// Bumped after an account is opened or closed and every handler has run, so
  /// things that show per-account settings (the theme) can reload.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static KeyValueStore _store = const SecureKeyValueStore();
  static final List<ScopeHandler> _handlers = [];

  /// The account whose data is open, or null when nobody is signed in.
  static String? get currentId => _id;

  /// Account ids come from the server (UUIDs). They are used in file names and
  /// storage keys, so anything else is refused.
  static bool isValidId(String id) => RegExp(r'^[A-Za-z0-9-]{8,64}$').hasMatch(id);

  /// A SharedPreferences key that belongs to the current account.
  static String key(String base) => _id == null ? base : '${base}__$_id';

  /// True when [prefsKey] belongs to the account [id].
  static bool belongsTo(String prefsKey, String id) => prefsKey.endsWith('__$id');

  /// Registers something that must follow the account: the database, the lock,
  /// the reminders. Handlers run in the order they were added.
  static void register(ScopeHandler handler) => _handlers.add(handler);

  /// Opens the space of [userId]. [adoptLegacy] is true the first time after the
  /// update that introduced accounts, when data saved before it (which has no
  /// owner) is given to this account.
  static Future<void> enter(String userId) async {
    if (!isValidId(userId)) throw ArgumentError('Not a valid account id.');
    if (_id == userId) return;
    if (_id != null) await leave();

    var legacy = false;
    for (final h in _handlers) {
      if (await h.hasLegacy()) legacy = true;
    }
    _id = userId;
    await _store.write(_kCurrent, userId);
    for (final h in _handlers) {
      await h.onEnter(userId, adoptLegacy: legacy);
    }
    changes.value++;
  }

  /// Closes the space. Nothing is deleted.
  static Future<void> leave() async {
    _id = null;
    try {
      await _store.delete(_kCurrent);
    } catch (_) {}
    for (final h in _handlers) {
      try {
        await h.onLeave();
      } catch (_) {}
    }
    changes.value++;
  }

  /// At start: opens the space of the account that was signed in last time.
  /// [fallbackId] is the account named by the saved login (for phones that were
  /// signed in before accounts had their own space).
  static Future<void> restore({String? fallbackId}) async {
    String? id;
    try {
      id = await _store.read(_kCurrent);
    } catch (_) {}
    id ??= fallbackId;
    if (id != null && isValidId(id)) await enter(id);
  }

  // ---- for tests ---------------------------------------------------------

  static void resetForTest({KeyValueStore? store}) {
    _id = null;
    _handlers.clear();
    _store = store ?? const SecureKeyValueStore();
  }
}

/// Something that keeps data per account.
abstract class ScopeHandler {
  /// True when data from before accounts existed is waiting to be adopted.
  Future<bool> hasLegacy();

  Future<void> onEnter(String userId, {required bool adoptLegacy});

  Future<void> onLeave();
}
