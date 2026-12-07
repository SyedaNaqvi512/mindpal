import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/models/backup_snapshot.dart';
import 'package:mindpal/features/backup/services/backup_auto.dart';
import 'package:mindpal/features/backup/services/backup_fingerprint.dart';

import 'backup_fakes.dart';

Map<String, Object?> _entry(int id, [String text = 'x']) =>
    {'id': id, 'content': text, 'mood': 3, 'created_at': '2026-12-06T20:00:00.000'};

BackupSnapshot _snap(Map<String, List<Map<String, Object?>>> t, [Map<String, String> prefs = const {}]) =>
    BackupSnapshot(createdAt: DateTime.utc(2026), tables: t, prefs: prefs);

void main() {
  group('fingerprint', () {
    test('the same data gives the same code', () {
      expect(backupFingerprint(_snap(sampleBackupTables())), backupFingerprint(_snap(sampleBackupTables())));
    });

    test('settings and the creation time do not change it', () {
      final a = backupFingerprint(_snap(sampleBackupTables()));
      final b = backupFingerprint(BackupSnapshot(
        createdAt: DateTime.utc(2030),
        tables: sampleBackupTables(),
        prefs: {'theme': 'skyMist'},
      ));
      expect(a, b);
    });

    test('an edited entry, a deleted entry and an added entry each change it', () {
      final base = backupFingerprint(_snap(sampleBackupTables()));

      final edited = sampleBackupTables();
      edited['journal_entries']![0] = {...edited['journal_entries']![0], 'content': 'changed'};
      expect(backupFingerprint(_snap(edited)), isNot(base));

      final deleted = sampleBackupTables();
      deleted['journal_entries']!.removeLast();
      expect(backupFingerprint(_snap(deleted)), isNot(base));

      final added = sampleBackupTables();
      added['journal_entries']!.add(_entry(10));
      expect(backupFingerprint(_snap(added)), isNot(base));
    });

    test('a reflection, exercise and chat change each change it', () {
      final base = backupFingerprint(_snap(sampleBackupTables()));
      for (final table in ['reflections', 'exercise_sessions', 'reflection_messages']) {
        final t = sampleBackupTables();
        t[table]!.removeLast();
        expect(backupFingerprint(_snap(t)), isNot(base), reason: table);
      }
    });

    test('column order and empty values do not matter', () {
      final a = _snap({
        'journal_entries': [
          {'id': 1, 'content': 'x', 'mood': 3, 'created_at': 't', 'updated_at': null},
        ],
      });
      final b = _snap({
        'journal_entries': [
          {'created_at': 't', 'mood': 3, 'content': 'x', 'id': 1},
        ],
      });
      expect(backupFingerprint(a), backupFingerprint(b));
    });

    test('it is a 64 character code that does not contain the text', () {
      final code = backupFingerprint(_snap(sampleBackupTables()));
      expect(code.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(code), isTrue);
    });
  });

  group('unsaved changes', () {
    test('right after a backup there are none', () async {
      final p = FakePhone(FakeBackupApi(), db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();
      expect((await p.service.status()).unsavedChanges, isFalse);
    });

    test('adding, editing or deleting an entry makes the backup out of date', () async {
      final p = FakePhone(FakeBackupApi(), db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();

      p.db.tables['journal_entries']!.add(_entry(5));
      expect((await p.service.status()).unsavedChanges, isTrue);
      await p.service.backupNow();
      expect((await p.service.status()).unsavedChanges, isFalse);

      p.db.tables['journal_entries']![0] = _entry(1, 'edited');
      expect((await p.service.status()).unsavedChanges, isTrue);
      await p.service.backupNow();

      p.db.tables['journal_entries']!.removeLast();
      expect((await p.service.status()).unsavedChanges, isTrue);
    });

    test('after a restore the phone matches the backup', () async {
      final api = FakeBackupApi();
      await FakePhone(api, db: FakeBackupDb(sampleBackupTables())).setUp();
      final phone = FakePhone(api);
      await phone.service.applyRestore(
        await phone.service.openWithPassphrase(await phone.service.fetchBackup(), goodPass),
      );
      expect((await phone.service.status()).unsavedChanges, isFalse);
    });

    test('an empty journal with no backup yet is not "unsaved"', () async {
      final p = FakePhone(FakeBackupApi());
      expect(await p.service.hasUnsavedChanges(), isFalse);
    });

    test('is not reported when backup is not on', () async {
      final p = FakePhone(FakeBackupApi(), db: FakeBackupDb(sampleBackupTables()));
      expect((await p.service.status()).unsavedChanges, isFalse);
    });
  });

  group('automatic weekly backup', () {
    final base = DateTime.now().add(const Duration(days: 8));

    Future<(FakePhone, FakeBackupApi)> readyPhone({bool auto = true}) async {
      final api = FakeBackupApi();
      final p = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();
      if (auto) await p.service.setAutomatic(true);
      return (p, api);
    }

    AutoBackup runner(FakePhone p, DateTime at, {bool Function()? signedIn}) =>
        AutoBackup(service: p.service, clock: () => at, stillSignedIn: signedIn);

    test('is off until the person turns it on', () async {
      final (p, api) = await readyPhone(auto: false);
      p.db.tables['journal_entries']!.add(_entry(5));
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.off);
      expect(api.revision, 1);
      expect((await p.service.status()).autoOn, isFalse);
    });

    test('needs the backup key on the phone', () async {
      final p = FakePhone(FakeBackupApi());
      await p.keyStore.saveAuto(accA, true);
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.noKey);
    });

    test('does nothing before a week has passed', () async {
      final (p, api) = await readyPhone();
      p.db.tables['journal_entries']!.add(_entry(5));
      expect(await runner(p, DateTime.now().add(const Duration(days: 3))).runIfDue(), AutoBackupOutcome.notDue);
      expect(api.revision, 1);
    });

    test('does nothing after a week when nothing changed', () async {
      final (p, api) = await readyPhone();
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.noChanges);
      expect(api.revision, 1);
    });

    test('saves a backup after a week when something changed', () async {
      final (p, api) = await readyPhone();
      p.db.tables['journal_entries']!.add(_entry(5, 'new entry'));
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.done);
      expect(api.revision, 2);
      expect((await p.service.status()).unsavedChanges, isFalse);

      final file = await FakePhone(api).service.fetchBackup();
      final opened = await FakePhone(api).service.openWithPassphrase(file, goodPass);
      expect(opened.snapshot.entryCount, 3);
    });

    test('a deletion counts as a change', () async {
      final (p, api) = await readyPhone();
      p.db.tables['journal_entries']!.removeLast();
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.done);
      expect(api.revision, 2);
    });

    test('a failure is remembered and not retried at once, then retried later', () async {
      final (p, api) = await readyPhone();
      p.db.tables['journal_entries']!.add(_entry(5));

      api.failNext = const BackupServerException('No internet connection.');
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.failed);
      expect((await p.service.status()).autoError, 'No internet connection.');
      expect(api.revision, 1);

      expect(await runner(p, base.add(const Duration(hours: 1))).runIfDue(), AutoBackupOutcome.triedRecently);
      expect(api.revision, 1);

      expect(await runner(p, base.add(const Duration(hours: 7))).runIfDue(), AutoBackupOutcome.done);
      expect(api.revision, 2);
      expect((await p.service.status()).autoError, isNull);
    });

    test('never replaces a newer backup from another phone', () async {
      final (p, api) = await readyPhone();

      // Another phone restores and saves a newer backup.
      final other = FakePhone(api);
      await other.service.applyRestore(
        await other.service.openWithPassphrase(await other.service.fetchBackup(), goodPass),
      );
      other.db.tables['journal_entries']!.add(_entry(77, 'from the other phone'));
      await other.service.backupNow();
      final newer = List<int>.of(api.bytes!);

      p.db.tables['journal_entries']!.add(_entry(5));
      expect(await runner(p, base).runIfDue(), AutoBackupOutcome.conflict);

      expect(api.bytes, newer);
      expect((await p.service.status()).autoError, contains('newer backup'));
    });

    test('stops if the account changed while it was checking', () async {
      final (p, api) = await readyPhone();
      p.db.tables['journal_entries']!.add(_entry(5));
      expect(await runner(p, base, signedIn: () => false).runIfDue(), AutoBackupOutcome.off);
      expect(api.revision, 1);
    });

    test('turning it on clears an old error and allows a try right away', () async {
      final (p, _) = await readyPhone(auto: false);
      await p.keyStore.saveAutoError(accA, 'old problem');
      await p.service.setAutomatic(true);
      final s = await p.service.status();
      expect(s.autoOn, isTrue);
      expect(s.autoError, isNull);

      await p.service.setAutomatic(false);
      expect((await p.service.status()).autoOn, isFalse);
    });

    test('each account has its own setting', () async {
      final (p, _) = await readyPhone();
      final other = FakePhone(FakeBackupApi(), account: accB);
      // same phone storage, other account
      await p.keyStore.saveAuto(accB, false);
      expect(await p.keyStore.loadAuto(accA), isTrue);
      expect(await p.keyStore.loadAuto(accB), isFalse);
      expect(await other.keyStore.loadAuto(accA), isFalse);
    });

    test('deleting the backup forgets the automatic settings', () async {
      final (p, _) = await readyPhone();
      await p.keyStore.saveAutoError(accA, 'x');
      await p.service.deleteBackup();
      expect(await p.keyStore.loadAuto(accA), isFalse);
      expect(await p.keyStore.loadAutoError(accA), isNull);
      expect(await p.keyStore.loadFingerprint(accA), isNull);
      expect(await p.keyStore.loadAttemptAt(accA), isNull);
    });
  });
}
