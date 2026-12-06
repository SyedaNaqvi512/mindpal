import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/services/recovery_key.dart';

void main() {
  group('RecoveryKey', () {
    test('has eight groups of four letters and digits', () {
      final text = RecoveryKey.format(RecoveryKey.generate());
      expect(RegExp(r'^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$').hasMatch(text), isTrue, reason: text);
    });

    test('text to bytes and back gives the same key', () {
      final rng = Random(7);
      for (var i = 0; i < 50; i++) {
        final bytes = RecoveryKey.generate(rng);
        final text = RecoveryKey.format(bytes);
        expect(RecoveryKey.parse(text), bytes);
      }
    });

    test('known value: all zero bytes is all A', () {
      expect(
        RecoveryKey.format(Uint8List(20)),
        'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA',
      );
      expect(RecoveryKey.parse('AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA'), Uint8List(20));
    });

    test('known value: all 255 bytes is all 7', () {
      final all = Uint8List.fromList(List.filled(20, 255));
      expect(RecoveryKey.format(all), '7777-7777-7777-7777-7777-7777-7777-7777');
      expect(RecoveryKey.parse('7777-7777-7777-7777-7777-7777-7777-7777'), all);
    });

    test('accepts small letters, spaces and missing dashes', () {
      final bytes = RecoveryKey.generate(Random(1));
      final text = RecoveryKey.format(bytes);
      expect(RecoveryKey.parse(text.toLowerCase()), bytes);
      expect(RecoveryKey.parse(text.replaceAll('-', ' ')), bytes);
      expect(RecoveryKey.parse(text.replaceAll('-', '')), bytes);
      expect(RecoveryKey.parse('  $text  '), bytes);
    });

    test('two generated keys are different', () {
      expect(
        RecoveryKey.format(RecoveryKey.generate()),
        isNot(RecoveryKey.format(RecoveryKey.generate())),
      );
    });

    test('wrong length is refused with a readable message', () {
      expect(() => RecoveryKey.parse('ABCD-EFGH'), throwsA(isA<BackupWrongKeyException>()));
      expect(() => RecoveryKey.parse(''), throwsA(isA<BackupWrongKeyException>()));
      expect(
        () => RecoveryKey.parse('AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA'),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });

    test('letters that are not in the alphabet are refused', () {
      // 0, 1, 8 and 9 are never used.
      expect(
        () => RecoveryKey.parse('0AAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA'),
        throwsA(isA<BackupWrongKeyException>()),
      );
      expect(
        () => RecoveryKey.parse('AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAA9'),
        throwsA(isA<BackupWrongKeyException>()),
      );
    });

    test('looksValid checks the form only', () {
      expect(RecoveryKey.looksValid(RecoveryKey.format(RecoveryKey.generate())), isTrue);
      expect(RecoveryKey.looksValid('nope'), isFalse);
    });

    test('format refuses a key of the wrong size', () {
      expect(() => RecoveryKey.format(Uint8List(10)), throwsArgumentError);
    });
  });
}
