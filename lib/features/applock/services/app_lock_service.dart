import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/key_value_store.dart';
import '../models/app_lock_logic.dart';

class AttemptResult {
  const AttemptResult({
    required this.ok,
    this.lockedFor,
    this.attemptsLeft = 0,
  });

  final bool ok;
  final Duration? lockedFor; // set while the lock is waiting
  final int attemptsLeft;
}

/// Keeps the PIN, the recovery answers and the fingerprint choice (FR-32).
/// Only salted hashes are stored, in the phone's secure storage. The PIN is a
/// screen lock: the journal is already encrypted with its own key.
class AppLockService extends ChangeNotifier {
  AppLockService._() : _store = const SecureKeyValueStore();

  /// For tests: a lock service that keeps its data in [store].
  AppLockService.forTest(KeyValueStore store) : _store = store;

  static final AppLockService instance = AppLockService._();

  static const pinLength = 4;

  static const _kEnabled = 'applock_enabled';
  static const _kPin = 'applock_pin';
  static const _kBio = 'applock_bio';
  static const _kQuestions = 'applock_questions';
  static const _kAnswers = 'applock_answers';
  static const _kPinFails = 'applock_pin_fails';
  static const _kPinLock = 'applock_pin_lock';
  static const _kRecFails = 'applock_rec_fails';
  static const _kRecLock = 'applock_rec_lock';

  final KeyValueStore _store;

  /// The account whose lock this is. Every account has its own PIN, recovery
  /// answers and fingerprint choice. Null while nobody is signed in.
  String? _user;

  String _k(String base) => _user == null ? base : '${base}_$_user';

  static const _allKeys = [
    _kEnabled, _kPin, _kBio, _kQuestions, _kAnswers,
    _kPinFails, _kPinLock, _kRecFails, _kRecLock,
  ];
  final LocalAuthentication _auth = LocalAuthentication();

  bool _enabled = false;
  bool _bio = false;

  /// True while a system dialog (fingerprint) is open, so the app does not lock itself.
  bool suspendAutoLock = false;

  bool get enabled => _enabled;
  bool get biometricEnabled => _bio;

  /// Read once before the first screen, so a locked app starts locked.
  Future<void> load() async {
    if (_user == null) {
      _enabled = false;
      _bio = false;
      return;
    }
    try {
      _enabled = await _store.read(_k(_kEnabled)) == '1';
      _bio = await _store.read(_k(_kBio)) == '1';
    } catch (_) {
      _enabled = false;
      _bio = false;
    }
  }

  // ---- accounts -------------------------------------------------------

  /// True when a PIN saved before accounts had their own space is still there.
  Future<bool> hasLegacy() async {
    try {
      return await _store.read(_kEnabled) != null || await _store.read(_kPin) != null;
    } catch (_) {
      return false;
    }
  }

  /// Opens [id]'s lock. With [adoptLegacy], a lock saved before accounts
  /// existed is given to this account (once, and never over an existing one).
  Future<void> switchUser(String id, {bool adoptLegacy = false}) async {
    _user = id;
    try {
      if (adoptLegacy &&
          await _store.read(_k(_kPin)) == null &&
          await _store.read(_k(_kEnabled)) == null) {
        _user = null;
        final old = <String, String>{};
        for (final k in _allKeys) {
          final v = await _store.read(k);
          if (v != null) old[k] = v;
        }
        _user = id;
        for (final e in old.entries) {
          await _store.write(_k(e.key), e.value);
        }
        _user = null;
        for (final k in old.keys) {
          await _store.delete(k);
        }
        _user = id;
      }
    } catch (_) {
      _user = id;
    }
    await load();
    notifyListeners();
  }

  /// Nobody is signed in: no lock applies. The saved PINs stay where they are.
  void unload() {
    _user = null;
    _enabled = false;
    _bio = false;
    notifyListeners();
  }

  // ---- setup ----------------------------------------------------------

  Future<void> setPin(String pin) async {
    await _store.write(_k(_kPin), hashSecret(pin));
    await _store.delete(_k(_kPinFails));
    await _store.delete(_k(_kPinLock));
  }

  Future<void> saveRecovery(List<String> ids, List<String> answers) async {
    final hashes = [for (final a in answers) hashSecret(normalizeAnswer(a))];
    await _store.write(_k(_kQuestions), jsonEncode(ids));
    await _store.write(_k(_kAnswers), jsonEncode(hashes));
    await _store.delete(_k(_kRecFails));
    await _store.delete(_k(_kRecLock));
  }

  Future<void> setBiometric(bool on) async {
    await _store.write(_k(_kBio), on ? '1' : '0');
    _bio = on;
    notifyListeners();
  }

  Future<void> enable() async {
    await _store.write(_k(_kEnabled), '1');
    _enabled = true;
    notifyListeners();
  }

  /// Turns the lock off and forgets the PIN, the answers and the fingerprint choice.
  Future<void> reset() async {
    for (final k in _allKeys) {
      try {
        await _store.delete(_k(k));
      } catch (_) {}
    }
    _enabled = false;
    _bio = false;
    notifyListeners();
  }

  // ---- checks ---------------------------------------------------------

  Future<AttemptResult> _attempt(
    String failsKey,
    String lockKey,
    Future<bool> Function() matches,
  ) async {
    final now = DateTime.now();
    final until = DateTime.tryParse(await _store.read(_k(lockKey)) ?? '');
    if (until != null && until.isAfter(now)) {
      return AttemptResult(ok: false, lockedFor: until.difference(now));
    }
    if (await matches()) {
      await _store.delete(_k(failsKey));
      await _store.delete(_k(lockKey));
      return const AttemptResult(ok: true);
    }
    final fails = (int.tryParse(await _store.read(_k(failsKey)) ?? '') ?? 0) + 1;
    await _store.write(_k(failsKey), '$fails');
    final wait = lockoutFor(fails);
    if (wait > Duration.zero) {
      await _store.write(_k(lockKey), now.add(wait).toIso8601String());
      return AttemptResult(ok: false, lockedFor: wait);
    }
    return AttemptResult(ok: false, attemptsLeft: attemptsLeft(fails));
  }

  Future<AttemptResult> verifyPin(String pin) =>
      _attempt(_kPinFails, _kPinLock, () async {
        final stored = await _store.read(_k(_kPin));
        return stored != null && verifySecret(pin, stored);
      });

  Future<List<String>> recoveryQuestionIds() async {
    try {
      final raw = await _store.read(_k(_kQuestions));
      if (raw == null) return const [];
      return (jsonDecode(raw) as List).whereType<String>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// All three answers must be right.
  Future<AttemptResult> verifyRecovery(List<String> answers) =>
      _attempt(_kRecFails, _kRecLock, () async {
        try {
          final raw = await _store.read(_k(_kAnswers));
          if (raw == null) return false;
          final hashes = (jsonDecode(raw) as List).whereType<String>().toList();
          if (hashes.length != answers.length) return false;
          var all = true;
          for (var i = 0; i < hashes.length; i++) {
            if (!verifySecret(normalizeAnswer(answers[i]), hashes[i])) {
              all = false;
            }
          }
          return all;
        } catch (_) {
          return false;
        }
      });

  // ---- fingerprint ----------------------------------------------------

  Future<bool> biometricsAvailable() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric(String reason) async {
    suspendAutoLock = true;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
      );
    } catch (_) {
      return false;
    } finally {
      await Future<void>.delayed(const Duration(seconds: 1));
      suspendAutoLock = false;
    }
  }
}