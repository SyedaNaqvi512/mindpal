import 'dart:typed_data';

import '../../../core/key_value_store.dart';
import '../../../core/user_scope.dart';
import '../models/backup_errors.dart';
import '../models/backup_snapshot.dart';
import 'backup_api.dart';
import 'backup_crypto.dart';
import 'backup_data_source.dart';
import 'backup_fingerprint.dart';
import 'backup_key_store.dart';
import 'backup_prefs.dart';

/// Where this account's backup stands, for the Backup screen.
class BackupStatus {
  const BackupStatus({
    required this.hasKeys,
    required this.remote,
    required this.localRevision,
    this.lastBackupAt,
    this.unsavedChanges = false,
    this.autoOn = false,
    this.autoError,
  });

  /// This phone holds the key and can back up without asking.
  final bool hasKeys;
  final RemoteBackupInfo remote;

  /// The revision this phone last saved or restored (0: never).
  final int localRevision;
  final DateTime? lastBackupAt;

  /// The journal changed since the last backup this phone saved or restored.
  final bool unsavedChanges;

  /// Automatic weekly backup is on.
  final bool autoOn;

  /// Why the last automatic backup did not finish, or null.
  final String? autoError;

  bool get remoteExists => remote.exists;

  /// Another phone saved a newer backup than the one this phone knows.
  bool get newerOnServer => hasKeys && remote.exists && remote.revision > localRevision;
}

/// A backup that was unlocked and checked, not yet written to the phone.
class OpenedRestore {
  const OpenedRestore({
    required this.snapshot,
    required this.keys,
    required this.revision,
    required this.createdAt,
  });
  final BackupSnapshot snapshot;
  final BackupKeys keys;
  final int revision;
  final DateTime createdAt;
}

class LocalSummary {
  const LocalSummary(this.entries, this.exercises);
  final int entries;
  final int exercises;
  bool get isEmpty => entries == 0 && exercises == 0;
}

/// Backup and restore for one account. The screens only call this.
class BackupService {
  BackupService({
    required this.accountId,
    required this.api,
    required this.data,
    required this.keyStore,
    this.crypto = const BackupCrypto(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The service for the signed-in account, using the real server and database.
  factory BackupService.forCurrentAccount() {
    final id = UserScope.currentId;
    if (id == null) throw StateError('No account is signed in.');
    final prefs = BackupPrefs();
    return BackupService(
      accountId: id,
      api: HttpBackupApi(),
      data: BackupDataService(
        db: SqfliteBackupDb(),
        readPrefs: prefs.read,
        applyPrefs: prefs.apply,
      ),
      keyStore: BackupKeyStore(const SecureKeyValueStore()),
    );
  }

  final String accountId;
  final BackupApi api;
  final BackupDataService data;
  final BackupKeyStore keyStore;
  final BackupCrypto crypto;
  final DateTime Function() _clock;

  // ---------- status ----------

  Future<BackupStatus> status() async {
    final remote = await api.info();
    final keys = await keyStore.load(accountId);
    return BackupStatus(
      hasKeys: keys != null,
      remote: remote,
      localRevision: await keyStore.loadRevision(accountId),
      lastBackupAt: await keyStore.loadLastBackupAt(accountId),
      unsavedChanges: keys != null && await hasUnsavedChanges(),
      autoOn: await keyStore.loadAuto(accountId),
      autoError: await keyStore.loadAutoError(accountId),
    );
  }

  /// True when the journal is different from the last backup this phone saved or
  /// restored (an entry added, edited or deleted, an exercise done, and so on).
  Future<bool> hasUnsavedChanges() async {
    final snapshot = await data.create();
    final saved = await keyStore.loadFingerprint(accountId);
    if (saved == null) return !snapshot.isEmpty;
    return saved != backupFingerprint(snapshot);
  }

  /// Turns automatic weekly backup on or off for this account.
  Future<void> setAutomatic(bool on) async {
    await keyStore.saveAuto(accountId, on);
    if (on) {
      await keyStore.saveAutoError(accountId, null);
      await keyStore.saveAttemptAt(accountId, DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
    }
  }

  Future<LocalSummary> localSummary() async {
    final s = await data.create();
    return LocalSummary(s.entryCount, s.exerciseCount);
  }

  // ---------- turning backup on ----------

  /// Makes the keys for a new backup. Nothing is saved or uploaded yet, so the
  /// person can read the recovery key first.
  Future<NewBackupKeys> prepare(String passphrase) =>
      crypto.createKeys(accountId: accountId, passphrase: passphrase);

  /// Keeps the keys and uploads the first backup. [replaceRevision] is the
  /// revision of an old backup to replace (0 when the account has none). If the
  /// server holds a different one, nothing is replaced and the keys are dropped.
  Future<void> activate(NewBackupKeys prepared, {int replaceRevision = 0}) async {
    await keyStore.save(accountId, prepared.keys);
    try {
      await _upload(prepared.keys, expected: replaceRevision);
    } on BackupConflictException {
      await keyStore.delete(accountId);
      rethrow;
    }
  }

  // ---------- backing up ----------

  /// Saves a new backup. With [replaceNewer], a newer backup from another phone is
  /// replaced (the person agreed to that).
  Future<void> backupNow({bool replaceNewer = false}) async {
    final keys = await keyStore.load(accountId);
    if (keys == null) {
      throw const BackupException('Set up backup first.');
    }
    var expected = await keyStore.loadRevision(accountId);
    if (replaceNewer) {
      final info = await api.info();
      expected = info.exists ? info.revision : 0;
    }
    await _upload(keys, expected: expected);
  }

  Future<void> _upload(BackupKeys keys, {required int expected}) async {
    final snapshot = await data.create();
    final now = _clock();
    final file = await crypto.seal(
      plaintext: snapshot.toBytes(),
      accountId: accountId,
      keys: keys,
      schema: BackupSnapshot.schema,
      now: now,
    );
    final saved = await api.upload(
      file,
      expectedRevision: expected,
      schemaVersion: BackupSnapshot.schema,
    );
    await keyStore.saveBackupState(accountId, revision: saved.revision, at: saved.updatedAt);
    await keyStore.saveFingerprint(accountId, backupFingerprint(snapshot));
  }

  // ---------- passphrase ----------

  /// A new passphrase. The backup on the server is saved again with it first, so
  /// the new passphrase opens what is stored there. The recovery key stays valid.
  Future<void> changePassphrase(String newPassphrase) async {
    final keys = await keyStore.load(accountId);
    if (keys == null) throw const BackupException('Set up backup first.');
    final updated = await crypto.changePassphrase(
      keys: keys,
      accountId: accountId,
      newPassphrase: newPassphrase,
    );
    await _upload(updated, expected: await keyStore.loadRevision(accountId));
    await keyStore.save(accountId, updated);
  }

  // ---------- restoring ----------

  /// Downloads the backup and checks that it is a MindPal backup of this account.
  /// Nothing is unlocked yet.
  Future<RemoteBackupFile> fetchBackup() async {
    final file = await api.download();
    if (file == null) {
      throw const BackupException('There is no backup for this account yet.');
    }
    final header = crypto.readHeader(file.bytes);
    if (header.account != accountId) throw const BackupWrongAccountException();
    return file;
  }

  /// When the downloaded backup was made (from its open header).
  DateTime backupDate(RemoteBackupFile file) => crypto.readHeader(file.bytes).created.toLocal();

  Future<OpenedRestore> openWithPassphrase(RemoteBackupFile file, String passphrase) async {
    final opened = await crypto.openWithPassphrase(
      file: file.bytes,
      accountId: accountId,
      passphrase: passphrase,
    );
    return _restoreFrom(opened, file);
  }

  Future<OpenedRestore> openWithRecoveryKey(RemoteBackupFile file, String recoveryKey) async {
    final opened = await crypto.openWithRecoveryKey(
      file: file.bytes,
      accountId: accountId,
      recoveryKey: recoveryKey,
    );
    return _restoreFrom(opened, file);
  }

  OpenedRestore _restoreFrom(OpenedBackup opened, RemoteBackupFile file) => OpenedRestore(
        snapshot: BackupSnapshot.fromBytes(Uint8List.fromList(opened.plaintext)),
        keys: opened.keys,
        revision: file.revision,
        createdAt: opened.header.created.toLocal(),
      );

  /// Replaces what is on the phone with the backup, then keeps its key so this
  /// phone can carry on backing up. Ask the person first.
  Future<void> applyRestore(OpenedRestore opened) async {
    await data.restore(opened.snapshot);
    await keyStore.save(accountId, opened.keys);
    await keyStore.saveBackupState(accountId, revision: opened.revision, at: _clock());
    await keyStore.saveFingerprint(accountId, backupFingerprint(opened.snapshot));
  }

  // ---------- turning off ----------

  /// Deletes the backup on the server and forgets the key on this phone.
  Future<void> deleteBackup() async {
    await api.delete();
    await keyStore.delete(accountId);
  }
}
