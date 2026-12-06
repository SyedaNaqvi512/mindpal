import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/services/backup_crypto.dart';

// Few rounds, so the tests are quick. The real app uses 210,000.
const crypto = BackupCrypto(iterations: 1000, minIterations: 1000);

const accountA = '11111111-aaaa-4aaa-8aaa-111111111111';
const accountB = '22222222-bbbb-4bbb-8bbb-222222222222';
const passphrase = 'blue-door-cloud-17';

Uint8List text(String s) => Uint8List.fromList(utf8.encode(s));

Future<(NewBackupKeys, Uint8List)> makeFile({
  String account = accountA,
  String data = 'my private journal',
}) async {
  final made = await crypto.createKeys(accountId: account, passphrase: passphrase);
  final file = await crypto.seal(
    plaintext: text(data),
    accountId: account,
    keys: made.keys,
    schema: 1,
  );
  return (made, file);
}

void main() {
  group('passphrase rules', () {
    test('accepts a normal passphrase', () {
      expect(BackupCrypto.passphraseProblem(passphrase), isNull);
      expect(BackupCrypto.passphraseProblem('correct horse battery'), isNull);
    });

    test('refuses short, blank and repeated ones', () {
      expect(BackupCrypto.passphraseProblem('short'), isNotNull);
      expect(BackupCrypto.passphraseProblem('123456789'), isNotNull);
      expect(BackupCrypto.passphraseProblem('          '), isNotNull);
      expect(BackupCrypto.passphraseProblem('aaaaaaaaaaaa'), isNotNull);
      expect(BackupCrypto.passphraseProblem('abababababab'), isNotNull);
    });

    test('createKeys refuses a weak passphrase', () async {
      await expectLater(
        crypto.createKeys(accountId: accountA, passphrase: 'short'),
        throwsA(isA<BackupException>()),
      );
    });
  });

  group('open with the passphrase', () {
    test('gives back exactly what was sealed', () async {
      final (_, file) = await makeFile();
      final opened = await crypto.openWithPassphrase(
        file: file,
        accountId: accountA,
        passphrase: passphrase,
      );
      expect(utf8.decode(opened.plaintext), 'my private journal');
    });

    test('works for a large backup', () async {
      final made = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      final big = Uint8List.fromList(List.generate(512 * 1024, (i) => i % 251));
      final file = await crypto.seal(
        plaintext: big, accountId: accountA, keys: made.keys, schema: 1);
      final clear = await crypto.open(file: file, dek: made.keys.dek);
      expect(clear, big);
    });

    test('a wrong passphrase is refused', () async {
      final (_, file) = await makeFile();
      await expectLater(
        crypto.openWithPassphrase(file: file, accountId: accountA, passphrase: 'wrong-passphrase-1'),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });

    test('the passphrase is case sensitive and spaces count', () async {
      final (_, file) = await makeFile();
      for (final p in ['Blue-door-cloud-17', 'blue-door-cloud-17 ', ' blue-door-cloud-17']) {
        await expectLater(
          crypto.openWithPassphrase(file: file, accountId: accountA, passphrase: p),
          throwsA(isA<BackupWrongKeyException>()),
          reason: p,
        );
      }
    });

    test('the returned keys can seal the next backup', () async {
      final (_, file) = await makeFile();
      final opened = await crypto.openWithPassphrase(
        file: file, accountId: accountA, passphrase: passphrase);
      final next = await crypto.seal(
        plaintext: text('second backup'),
        accountId: accountA,
        keys: opened.keys,
        schema: 1,
      );
      final again = await crypto.openWithPassphrase(
        file: next, accountId: accountA, passphrase: passphrase);
      expect(utf8.decode(again.plaintext), 'second backup');
    });
  });

  group('open with the recovery key', () {
    test('opens the same backup the passphrase opens', () async {
      final (made, file) = await makeFile();
      final opened = await crypto.openWithRecoveryKey(
        file: file, accountId: accountA, recoveryKey: made.recoveryKey);
      expect(utf8.decode(opened.plaintext), 'my private journal');
      expect(opened.keys.dek, made.keys.dek);
    });

    test('works typed in small letters without dashes', () async {
      final (made, file) = await makeFile();
      final typed = made.recoveryKey.toLowerCase().replaceAll('-', '');
      final opened = await crypto.openWithRecoveryKey(
        file: file, accountId: accountA, recoveryKey: typed);
      expect(utf8.decode(opened.plaintext), 'my private journal');
    });

    test('another valid-looking key is refused', () async {
      final (_, file) = await makeFile();
      final other = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      await expectLater(
        crypto.openWithRecoveryKey(
          file: file, accountId: accountA, recoveryKey: other.recoveryKey),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });

    test('a badly typed key is refused with a clear message', () async {
      final (_, file) = await makeFile();
      await expectLater(
        crypto.openWithRecoveryKey(file: file, accountId: accountA, recoveryKey: 'ABC'),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });

    test('the recovery key still works for a later backup', () async {
      final (made, _) = await makeFile();
      final later = await crypto.seal(
        plaintext: text('later'), accountId: accountA, keys: made.keys, schema: 1);
      final opened = await crypto.openWithRecoveryKey(
        file: later, accountId: accountA, recoveryKey: made.recoveryKey);
      expect(utf8.decode(opened.plaintext), 'later');
    });
  });

  group('accounts', () {
    test('a backup of account A will not open for account B', () async {
      final (made, file) = await makeFile();
      await expectLater(
        crypto.openWithPassphrase(file: file, accountId: accountB, passphrase: passphrase),
        throwsA(isA<BackupWrongAccountException>()),
      );
      await expectLater(
        crypto.openWithRecoveryKey(file: file, accountId: accountB, recoveryKey: made.recoveryKey),
        throwsA(isA<BackupWrongAccountException>()),
      );
    });

    test('even with the right key, the account is checked', () async {
      final (made, file) = await makeFile();
      await expectLater(
        crypto.open(file: file, dek: made.keys.dek, expectedAccount: accountB),
        throwsA(isA<BackupWrongAccountException>()),
      );
    });

    test('a slot copied into another account does not unlock', () async {
      final (made, _) = await makeFile();
      await expectLater(
        crypto.unlockWithPassphrase(
          slots: made.keys.slots, accountId: accountB, passphrase: passphrase),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });
  });

  group('tampering and damage', () {
    test('a changed byte in the data is detected', () async {
      final (_, file) = await makeFile();
      final bad = Uint8List.fromList(file);
      bad[bad.length - 20] ^= 0x01;
      await expectLater(
        crypto.openWithPassphrase(file: bad, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a changed byte in the tag is detected', () async {
      final (_, file) = await makeFile();
      final bad = Uint8List.fromList(file);
      bad[bad.length - 1] ^= 0x80;
      await expectLater(
        crypto.openWithPassphrase(file: bad, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a changed header is detected', () async {
      final (_, file) = await makeFile();
      // Change the date in the header text (a harmless-looking field).
      final headerLength = ByteData.sublistView(file, 5, 9).getUint32(0);
      final headerText = utf8.decode(file.sublist(9, 9 + headerLength));
      final at = headerText.indexOf('"created":"') + '"created":"'.length;
      final bad = Uint8List.fromList(file);
      bad[9 + at + 3] = bad[9 + at + 3] == 0x39 ? 0x38 : 0x39; // change a digit
      await expectLater(
        crypto.openWithPassphrase(file: bad, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a changed key slot is refused', () async {
      final (made, file) = await makeFile();
      final slots = Map<String, dynamic>.of(made.keys.slots);
      final slot = Map<String, dynamic>.of(slots['passphrase'] as Map<String, dynamic>);
      final w = base64Decode(slot['wrapped'] as String);
      w[0] ^= 1;
      slot['wrapped'] = base64Encode(w);
      slots['passphrase'] = slot;
      await expectLater(
        crypto.unlockWithPassphrase(slots: slots, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupWrongKeyException>()),
      );
      expect(file, isNotEmpty);
    });

    test('files that are not backups are refused', () async {
      final junk = <Uint8List>[
        Uint8List(0),
        Uint8List(10),
        text('hello this is not a backup file at all, just text'),
        Uint8List.fromList(List.filled(200, 0)),
      ];
      for (final f in junk) {
        await expectLater(
          crypto.openWithPassphrase(file: f, accountId: accountA, passphrase: passphrase),
          throwsA(isA<BackupFormatException>()),
        );
        expect(() => crypto.readHeader(f), throwsA(isA<BackupFormatException>()));
      }
    });

    test('a cut-short file is refused', () async {
      final (_, file) = await makeFile();
      for (final n in [5, 9, 30, file.length - 1, file.length ~/ 2]) {
        await expectLater(
          crypto.openWithPassphrase(
            file: Uint8List.sublistView(file, 0, n),
            accountId: accountA,
            passphrase: passphrase,
          ),
          throwsA(isA<BackupException>()),
          reason: 'cut at $n',
        );
      }
    });

    test('a header length that points past the file is refused', () async {
      final (_, file) = await makeFile();
      final bad = Uint8List.fromList(file);
      ByteData.sublistView(bad, 5, 9).setUint32(0, 0x7FFFFFFF);
      expect(() => crypto.readHeader(bad), throwsA(isA<BackupFormatException>()));
    });

    test('a file from a newer version says so', () async {
      final (_, file) = await makeFile();
      final bad = Uint8List.fromList(file)..[4] = 2;
      expect(() => crypto.readHeader(bad), throwsA(isA<BackupUnsupportedException>()));
    });

    test('a file asking for too few rounds is refused', () async {
      final weak = const BackupCrypto(iterations: 1000, minIterations: 1000);
      final strict = const BackupCrypto(iterations: 1000, minIterations: 100000);
      final made = await weak.createKeys(accountId: accountA, passphrase: passphrase);
      final file = await weak.seal(
        plaintext: text('x'), accountId: accountA, keys: made.keys, schema: 1);
      await expectLater(
        strict.openWithPassphrase(file: file, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('a file asking for far too many rounds is refused', () async {
      final made = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      final slots = Map<String, dynamic>.of(made.keys.slots);
      final slot = Map<String, dynamic>.of(slots['passphrase'] as Map<String, dynamic>);
      slot['iterations'] = 2000000000;
      slots['passphrase'] = slot;
      await expectLater(
        crypto.unlockWithPassphrase(slots: slots, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('what the file shows', () {
    test('the journal text is not readable in the file', () async {
      final (_, file) = await makeFile(data: 'SECRET-JOURNAL-WORDS');
      expect(latin1.decode(file, allowInvalid: true).contains('SECRET-JOURNAL-WORDS'), isFalse);
    });

    test('the passphrase and recovery key are not in the file', () async {
      final (made, file) = await makeFile();
      final all = latin1.decode(file, allowInvalid: true);
      expect(all.contains(passphrase), isFalse);
      expect(all.contains(made.recoveryKey.replaceAll('-', '')), isFalse);
      expect(all.contains(base64Encode(made.keys.dek)), isFalse);
    });

    test('two backups of the same data differ (new random nonce each time)', () async {
      final made = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      final a = await crypto.seal(plaintext: text('same'), accountId: accountA, keys: made.keys, schema: 1);
      final b = await crypto.seal(plaintext: text('same'), accountId: accountA, keys: made.keys, schema: 1);
      expect(a, isNot(b));
    });

    test('the header holds the account, date, schema and slots', () async {
      final made = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      final when = DateTime.utc(2026, 12, 6, 17, 30);
      final file = await crypto.seal(
        plaintext: text('x'), accountId: accountA, keys: made.keys, schema: 1, now: when);
      final h = crypto.readHeader(file);
      expect(h.account, accountA);
      expect(h.created, when);
      expect(h.schema, 1);
      expect(h.formatVersion, 1);
      expect(h.slots.keys, containsAll(['passphrase', 'recovery']));
    });

    test('every set of keys is new', () async {
      final a = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      final b = await crypto.createKeys(accountId: accountA, passphrase: passphrase);
      expect(a.keys.dek, isNot(b.keys.dek));
      expect(a.recoveryKey, isNot(b.recoveryKey));
    });
  });

  group('changing the passphrase', () {
    test('the new passphrase opens new backups and the old one does not', () async {
      final (made, _) = await makeFile();
      final changed = await crypto.changePassphrase(
        keys: made.keys, accountId: accountA, newPassphrase: 'a-brand-new-phrase-9');
      final file = await crypto.seal(
        plaintext: text('after change'), accountId: accountA, keys: changed, schema: 1);

      final ok = await crypto.openWithPassphrase(
        file: file, accountId: accountA, passphrase: 'a-brand-new-phrase-9');
      expect(utf8.decode(ok.plaintext), 'after change');

      await expectLater(
        crypto.openWithPassphrase(file: file, accountId: accountA, passphrase: passphrase),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });

    test('the saved recovery key keeps working', () async {
      final (made, _) = await makeFile();
      final changed = await crypto.changePassphrase(
        keys: made.keys, accountId: accountA, newPassphrase: 'a-brand-new-phrase-9');
      final file = await crypto.seal(
        plaintext: text('after change'), accountId: accountA, keys: changed, schema: 1);
      final opened = await crypto.openWithRecoveryKey(
        file: file, accountId: accountA, recoveryKey: made.recoveryKey);
      expect(utf8.decode(opened.plaintext), 'after change');
      expect(changed.dek, made.keys.dek);
    });

    test('a weak new passphrase is refused', () async {
      final (made, _) = await makeFile();
      await expectLater(
        crypto.changePassphrase(keys: made.keys, accountId: accountA, newPassphrase: 'short'),
        throwsA(isA<BackupException>()),
      );
    });
  });
}
