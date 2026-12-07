import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/widgets/backup_widgets.dart';

import 'backup_fakes.dart';

void main() {
  group('turning backup on', () {
    test('a new account has no backup and no key', () async {
      final p = FakePhone(FakeBackupApi());
      final s = await p.service.status();
      expect(s.hasKeys, isFalse);
      expect(s.remoteExists, isFalse);
      expect(s.localRevision, 0);
      expect(s.lastBackupAt, isNull);
    });

    test('setting up uploads revision 1 and keeps the key on the phone', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();

      final s = await p.service.status();
      expect(s.hasKeys, isTrue);
      expect(s.remote.revision, 1);
      expect(s.localRevision, 1);
      expect(s.lastBackupAt, isNotNull);
      expect(s.newerOnServer, isFalse);
      expect(api.uploads, 1);
    });

    test('the uploaded file does not show the journal text', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();
      final text = String.fromCharCodes(api.bytes!);
      expect(text.contains('A hard day'), isFalse);
      expect(text.contains(goodPass), isFalse);
    });

    test('a weak passphrase is refused before anything is made', () async {
      final p = FakePhone(FakeBackupApi());
      await expectLater(p.service.prepare('short'), throwsA(isA<BackupException>()));
    });

    test('if the first upload fails because of the network, the key is kept for a retry', () async {
      final api = FakeBackupApi()..failNext = const BackupServerException('No internet');
      final p = FakePhone(api);
      await expectLater(p.setUp(), throwsA(isA<BackupServerException>()));
      expect((await p.keyStore.load(accA)), isNotNull);
      await p.service.backupNow();
      expect(api.revision, 1);
    });

    test('an account that already has a backup is not overwritten by a new setup', () async {
      final api = FakeBackupApi();
      final first = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await first.setUp();
      final before = List<int>.of(api.bytes!);

      final second = FakePhone(api);
      await expectLater(second.setUp(), throwsA(isA<BackupConflictException>()));

      expect(api.bytes, before);
      expect(await second.keyStore.load(accA), isNull); // the new key was dropped
    });

    test('replacing an old backup works when the person agrees', () async {
      final api = FakeBackupApi();
      final first = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await first.setUp();

      final second = FakePhone(api);
      final recovery = await second.setUp(replaceRevision: 1);

      expect(api.revision, 2);
      // The new recovery key opens the new backup; the old phone's key no longer does.
      final file = await second.service.fetchBackup();
      final opened = await second.service.openWithRecoveryKey(file, recovery);
      expect(opened.snapshot.entryCount, 0);
    });
  });

  group('backing up', () {
    test('each backup adds one to the revision and carries the latest data', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();

      p.db.tables['journal_entries']!.add(
        {'id': 3, 'content': 'New one', 'mood': 3, 'created_at': '2026-12-05T20:00:00.000'},
      );
      await p.service.backupNow();

      expect(api.revision, 2);
      expect((await p.service.status()).localRevision, 2);

      final file = await p.service.fetchBackup();
      final opened = await p.service.openWithPassphrase(file, goodPass);
      expect(opened.snapshot.entryCount, 3);
    });

    test('backing up before setup says to set up first', () async {
      final p = FakePhone(FakeBackupApi());
      await expectLater(p.service.backupNow(), throwsA(isA<BackupException>()));
    });

    test('a network failure keeps the old revision', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api);
      await p.setUp();
      api.failNext = const BackupServerException('No internet');
      await expectLater(p.service.backupNow(), throwsA(isA<BackupServerException>()));
      expect((await p.service.status()).localRevision, 1);
    });

    test('settings travel with the backup', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api, prefs: {'theme': 'skyMist'});
      await p.setUp();
      final file = await p.service.fetchBackup();
      final opened = await p.service.openWithPassphrase(file, goodPass);
      expect(opened.snapshot.prefs, {'theme': 'skyMist'});
    });
  });

  group('two phones', () {
    test('a second phone sees the backup but not the key', () async {
      final api = FakeBackupApi();
      await FakePhone(api, db: FakeBackupDb(sampleBackupTables())).setUp();

      final newPhone = FakePhone(api);
      final s = await newPhone.service.status();
      expect(s.hasKeys, isFalse);
      expect(s.remoteExists, isTrue);
      expect(s.remote.revision, 1);
    });

    test('restoring on the new phone brings the data and the key back', () async {
      final api = FakeBackupApi();
      await FakePhone(api, db: FakeBackupDb(sampleBackupTables()), prefs: {'theme': 'roseCream'}).setUp();

      final newPhone = FakePhone(api);
      final file = await newPhone.service.fetchBackup();
      final opened = await newPhone.service.openWithPassphrase(file, goodPass);
      await newPhone.service.applyRestore(opened);

      expect(newPhone.db.tables, sampleBackupTables());
      expect(newPhone.prefs, {'theme': 'roseCream'});
      final s = await newPhone.service.status();
      expect(s.hasKeys, isTrue);
      expect(s.localRevision, 1);

      // And it can keep backing up without asking for the passphrase again.
      await newPhone.service.backupNow();
      expect(api.revision, 2);
    });

    test('the recovery key restores too', () async {
      final api = FakeBackupApi();
      final recovery = await FakePhone(api, db: FakeBackupDb(sampleBackupTables())).setUp();

      final newPhone = FakePhone(api);
      final file = await newPhone.service.fetchBackup();
      final opened = await newPhone.service.openWithRecoveryKey(file, recovery);
      await newPhone.service.applyRestore(opened);
      expect(newPhone.db.tables, sampleBackupTables());
    });

    test('an old phone cannot overwrite a newer backup', () async {
      final api = FakeBackupApi();
      final phoneA = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await phoneA.setUp();

      // Phone B restores, adds an entry and backs up.
      final phoneB = FakePhone(api);
      await phoneB.service.applyRestore(
        await phoneB.service.openWithPassphrase(await phoneB.service.fetchBackup(), goodPass),
      );
      phoneB.db.tables['journal_entries']!.add(
        {'id': 9, 'content': 'From phone B', 'mood': 3, 'created_at': '2026-12-06T20:00:00.000'},
      );
      await phoneB.service.backupNow();
      final newer = List<int>.of(api.bytes!);

      // Phone A still thinks revision 1 is current.
      expect((await phoneA.service.status()).newerOnServer, isTrue);
      await expectLater(
        phoneA.service.backupNow(),
        throwsA(isA<BackupConflictException>().having((e) => e.serverRevision, 'revision', 2)),
      );
      expect(api.bytes, newer);

      // After the person agrees to replace it, it works.
      await phoneA.service.backupNow(replaceNewer: true);
      expect(api.revision, 3);
    });
  });

  group('restore safety', () {
    test('a wrong passphrase changes nothing on the phone', () async {
      final api = FakeBackupApi();
      await FakePhone(api, db: FakeBackupDb(sampleBackupTables())).setUp();

      final phone = FakePhone(api, db: FakeBackupDb({
        'journal_entries': [
          {'id': 7, 'content': 'local only', 'mood': 3, 'created_at': '2026-12-06T20:00:00.000'},
        ],
      }));
      final file = await phone.service.fetchBackup();
      await expectLater(
        phone.service.openWithPassphrase(file, 'not-the-passphrase'),
        throwsA(isA<BackupWrongKeyException>()),
      );
      expect(phone.db.replaced, 0);
      expect(phone.db.tables['journal_entries']!.single['id'], 7);
      expect(await phone.keyStore.load(accA), isNull);
    });

    test('a wrong recovery key changes nothing', () async {
      final api = FakeBackupApi();
      await FakePhone(api, db: FakeBackupDb(sampleBackupTables())).setUp();
      final phone = FakePhone(api);
      final file = await phone.service.fetchBackup();
      await expectLater(
        phone.service.openWithRecoveryKey(file, 'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA'),
        throwsA(isA<BackupWrongKeyException>()),
      );
      expect(phone.db.replaced, 0);
    });

    test('another account cannot open this account\'s backup file', () async {
      final api = FakeBackupApi();
      await FakePhone(api, db: FakeBackupDb(sampleBackupTables())).setUp();

      // The server would never send it, but even if it did, account B refuses it.
      final intruder = FakePhone(api, account: accB);
      await expectLater(intruder.service.fetchBackup(), throwsA(isA<BackupWrongAccountException>()));
    });

    test('with no backup on the server, restoring says so', () async {
      final p = FakePhone(FakeBackupApi());
      await expectLater(p.service.fetchBackup(), throwsA(isA<BackupException>()));
    });

    test('a damaged file on the server is refused', () async {
      final api = FakeBackupApi();
      await FakePhone(api).setUp();
      api.bytes![api.bytes!.length - 5] ^= 0xFF;
      final p = FakePhone(api);
      final file = await p.service.fetchBackup();
      await expectLater(
        p.service.openWithPassphrase(file, goodPass),
        throwsA(isA<BackupFormatException>()),
      );
      expect(p.db.replaced, 0);
    });

    test('localSummary counts what a restore would replace', () async {
      final p = FakePhone(FakeBackupApi(), db: FakeBackupDb(sampleBackupTables()));
      final sum = await p.service.localSummary();
      expect(sum.entries, 2);
      expect(sum.exercises, 1);
      expect(sum.isEmpty, isFalse);
      expect((await FakePhone(FakeBackupApi()).service.localSummary()).isEmpty, isTrue);
    });
  });

  group('changing the passphrase', () {
    test('the new passphrase opens the saved backup and the old one does not', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      final recovery = await p.setUp();

      await p.service.changePassphrase('a-brand-new-phrase-9');
      expect(api.revision, 2);

      final other = FakePhone(api);
      final file = await other.service.fetchBackup();
      expect((await other.service.openWithPassphrase(file, 'a-brand-new-phrase-9')).snapshot.entryCount, 2);
      await expectLater(
        other.service.openWithPassphrase(file, goodPass),
        throwsA(isA<BackupWrongKeyException>()),
      );
      expect((await other.service.openWithRecoveryKey(file, recovery)).snapshot.entryCount, 2);
    });

    test('if the upload fails, the old passphrase is still the current one', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api);
      await p.setUp();
      api.failNext = const BackupServerException('No internet');
      await expectLater(p.service.changePassphrase('a-brand-new-phrase-9'), throwsA(isA<BackupServerException>()));

      final file = await FakePhone(api).service.fetchBackup();
      expect((await FakePhone(api).service.openWithPassphrase(file, goodPass)).snapshot.entryCount, 0);
    });

    test('needs backup to be on', () async {
      final p = FakePhone(FakeBackupApi());
      await expectLater(p.service.changePassphrase('a-brand-new-phrase-9'), throwsA(isA<BackupException>()));
    });

    test('a weak new passphrase is refused', () async {
      final p = FakePhone(FakeBackupApi());
      await p.setUp();
      await expectLater(p.service.changePassphrase('short'), throwsA(isA<BackupException>()));
    });
  });

  group('turning backup off', () {
    test('deletes the server copy and the key on the phone, not the journal', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api, db: FakeBackupDb(sampleBackupTables()));
      await p.setUp();

      await p.service.deleteBackup();

      expect(api.bytes, isNull);
      final s = await p.service.status();
      expect(s.hasKeys, isFalse);
      expect(s.remoteExists, isFalse);
      expect(s.localRevision, 0);
      expect(p.db.tables, sampleBackupTables());
    });

    test('if the server cannot be reached, the key is kept', () async {
      final api = FakeBackupApi();
      final p = FakePhone(api);
      await p.setUp();
      api.failNext = const BackupServerException('No internet');
      await expectLater(p.service.deleteBackup(), throwsA(isA<BackupServerException>()));
      expect(await p.keyStore.load(accA), isNotNull);
    });
  });

  group('messages', () {
    test('backup errors show their own message', () {
      expect(backupErrorText(const BackupWrongKeyException()), contains('does not open'));
      expect(backupErrorText(const BackupFormatException()), contains('damaged'));
    });

    test('anything else is turned into a plain sentence', () {
      expect(backupErrorText(StateError('x')), 'Something went wrong. Please try again.');
      expect(backupErrorText(Exception('x')), 'Something went wrong. Please try again.');
    });
  });
}
