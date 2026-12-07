import 'dart:convert';

import '../../../core/key_value_store.dart';
import 'backup_crypto.dart';

/// Keeps one account's backup key on the phone, in secure storage, next to its
/// database key. Without it the phone asks for the passphrase again.
/// Also remembers which backup revision this phone last saved or restored, which
/// the server uses to refuse an old upload (Part 13a).
class BackupKeyStore {
  BackupKeyStore(this._store);
  final KeyValueStore _store;

  static String _dek(String id) => 'backup_dek__$id';
  static String _slots(String id) => 'backup_slots__$id';
  static String _revision(String id) => 'backup_revision__$id';
  static String _at(String id) => 'backup_at__$id';
  static String _auto(String id) => 'backup_auto__$id';
  static String _attempt(String id) => 'backup_attempt__$id';
  static String _autoError(String id) => 'backup_auto_error__$id';
  static String _fingerprint(String id) => 'backup_fingerprint__$id';

  Future<BackupKeys?> load(String accountId) async {
    final dek = await _store.read(_dek(accountId));
    final slots = await _store.read(_slots(accountId));
    if (dek == null || slots == null) return null;
    try {
      final decoded = jsonDecode(slots);
      if (decoded is! Map<String, dynamic>) return null;
      final bytes = base64Decode(dek);
      if (bytes.length != 32) return null;
      return BackupKeys(dek: bytes, slots: decoded);
    } on FormatException {
      return null;
    }
  }

  Future<void> save(String accountId, BackupKeys keys) async {
    await _store.write(_dek(accountId), base64Encode(keys.dek));
    await _store.write(_slots(accountId), jsonEncode(keys.slots));
  }

  Future<int> loadRevision(String accountId) async =>
      int.tryParse(await _store.read(_revision(accountId)) ?? '') ?? 0;

  /// In the phone's own time zone, so it reads correctly on screen.
  Future<DateTime?> loadLastBackupAt(String accountId) async =>
      DateTime.tryParse(await _store.read(_at(accountId)) ?? '')?.toLocal();

  Future<void> saveBackupState(String accountId, {required int revision, required DateTime at}) async {
    await _store.write(_revision(accountId), '$revision');
    await _store.write(_at(accountId), at.toUtc().toIso8601String());
  }

  // ---------- automatic backup (Part 13d) ----------

  /// Off until the person turns it on.
  Future<bool> loadAuto(String accountId) async => await _store.read(_auto(accountId)) == '1';

  Future<void> saveAuto(String accountId, bool on) async {
    if (on) {
      await _store.write(_auto(accountId), '1');
    } else {
      await _store.delete(_auto(accountId));
    }
  }

  /// When an automatic backup was last tried (a failed try is not repeated at once).
  Future<DateTime?> loadAttemptAt(String accountId) async =>
      DateTime.tryParse(await _store.read(_attempt(accountId)) ?? '');

  Future<void> saveAttemptAt(String accountId, DateTime at) =>
      _store.write(_attempt(accountId), at.toUtc().toIso8601String());

  /// Why the last automatic backup did not finish, or null.
  Future<String?> loadAutoError(String accountId) => _store.read(_autoError(accountId));

  Future<void> saveAutoError(String accountId, String? message) async {
    if (message == null) {
      await _store.delete(_autoError(accountId));
    } else {
      await _store.write(_autoError(accountId), message);
    }
  }

  /// Code of the data in the last backup this phone saved or restored.
  Future<String?> loadFingerprint(String accountId) => _store.read(_fingerprint(accountId));

  Future<void> saveFingerprint(String accountId, String code) =>
      _store.write(_fingerprint(accountId), code);

  /// Account deletion: forget everything about this account's backup.
  Future<void> delete(String accountId) async {
    await _store.delete(_dek(accountId));
    await _store.delete(_slots(accountId));
    await _store.delete(_revision(accountId));
    await _store.delete(_at(accountId));
    await _store.delete(_auto(accountId));
    await _store.delete(_attempt(accountId));
    await _store.delete(_autoError(accountId));
    await _store.delete(_fingerprint(accountId));
  }
}
