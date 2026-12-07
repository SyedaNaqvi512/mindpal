import 'dart:async';

import '../../../core/user_scope.dart';
import '../models/backup_errors.dart';
import '../widgets/backup_widgets.dart';
import 'backup_key_store.dart';
import 'backup_service.dart';

enum AutoBackupOutcome {
  off,
  noKey,
  triedRecently,
  notDue,
  noChanges,
  done,
  conflict,
  failed,
}

/// Saves a backup by itself, about once a week, when the person turned that on.
///
/// It runs while the app is open (the app calls it a little after it starts or
/// comes back to the screen), so it needs no background permission. It only
/// saves when something changed since the last backup. It never replaces a newer
/// backup from another phone: that is left for the person to decide. A failed
/// try is not repeated for a few hours, and the reason is shown on the Backup
/// screen.
class AutoBackup {
  AutoBackup({
    required this.service,
    this.interval = const Duration(days: 7),
    this.retryAfter = const Duration(hours: 6),
    DateTime Function()? clock,
    bool Function()? stillSignedIn,
  })  : _clock = clock ?? DateTime.now,
        _stillSignedIn = stillSignedIn ?? (() => true);

  final BackupService service;
  final Duration interval;
  final Duration retryAfter;
  final DateTime Function() _clock;
  final bool Function() _stillSignedIn;

  BackupKeyStore get _keys => service.keyStore;
  String get _id => service.accountId;

  Future<AutoBackupOutcome> runIfDue() async {
    if (!await _keys.loadAuto(_id)) return AutoBackupOutcome.off;
    if (await _keys.load(_id) == null) return AutoBackupOutcome.noKey;

    final now = _clock();

    final attempt = await _keys.loadAttemptAt(_id);
    if (attempt != null && now.difference(attempt) < retryAfter) {
      return AutoBackupOutcome.triedRecently;
    }

    final last = await _keys.loadLastBackupAt(_id);
    if (last != null && now.difference(last) < interval) return AutoBackupOutcome.notDue;

    if (!await service.hasUnsavedChanges()) return AutoBackupOutcome.noChanges;

    // The person may have switched account while we were checking.
    if (!_stillSignedIn()) return AutoBackupOutcome.off;

    await _keys.saveAttemptAt(_id, now);
    try {
      await service.backupNow();
      await _keys.saveAutoError(_id, null);
      return AutoBackupOutcome.done;
    } on BackupConflictException {
      await _keys.saveAutoError(
        _id,
        'Another phone saved a newer backup, so this phone did not replace it. '
        'Open this screen to restore it or replace it.',
      );
      return AutoBackupOutcome.conflict;
    } catch (e) {
      await _keys.saveAutoError(_id, backupErrorText(e));
      return AutoBackupOutcome.failed;
    }
  }
}

/// Starts [AutoBackup] for the signed-in account. Never throws and never runs twice
/// at the same time. Called by the app shell.
class AutoBackupRunner {
  AutoBackupRunner._();

  static bool _running = false;

  static Future<void> run() async {
    if (_running) return;
    final id = UserScope.currentId;
    if (id == null) return;
    _running = true;
    try {
      final service = BackupService.forCurrentAccount();
      await AutoBackup(
        service: service,
        stillSignedIn: () => UserScope.currentId == id,
      ).runIfDue();
    } catch (_) {
      // Automatic backup is a convenience. A problem here must never reach the person.
    } finally {
      _running = false;
    }
  }
}
