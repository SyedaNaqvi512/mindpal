import 'dart:math';
import 'dart:typed_data';

import '../models/backup_errors.dart';

/// The recovery key: 160 random bits written as 32 letters and digits in groups
/// of four, for example `ABCD-EFGH-IJKL-MNOP-QRST-UVWX-YZ23-4567`. It opens the
/// backup if the passphrase is forgotten. Only letters A to Z and digits 2 to 7
/// are used, so it can be read out and written down without mix-ups.
class RecoveryKey {
  RecoveryKey._();

  static const int byteLength = 20;
  static const int textLength = 32;
  static const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static Uint8List generate([Random? random]) {
    final r = random ?? Random.secure();
    return Uint8List.fromList(List<int>.generate(byteLength, (_) => r.nextInt(256)));
  }

  /// 20 bytes to `XXXX-XXXX-...` text.
  static String format(Uint8List bytes) {
    if (bytes.length != byteLength) {
      throw ArgumentError('A recovery key has $byteLength bytes.');
    }
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bits += 8;
      while (bits >= 5) {
        out.write(_alphabet[(buffer >> (bits - 5)) & 31]);
        bits -= 5;
      }
      buffer &= (1 << bits) - 1;
    }
    final text = out.toString();
    final groups = <String>[];
    for (var i = 0; i < text.length; i += 4) {
      groups.add(text.substring(i, i + 4));
    }
    return groups.join('-');
  }

  /// Text typed by the person to bytes. Spaces, dashes and small letters are
  /// accepted. Anything else is a [BackupWrongKeyException].
  static Uint8List parse(String text) {
    final clean = text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    if (clean.length != textLength) {
      throw const BackupWrongKeyException(
        'A recovery key has 32 letters and digits. Check what you typed.',
      );
    }
    final out = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final ch in clean.split('')) {
      final index = _alphabet.indexOf(ch);
      if (index < 0) {
        throw const BackupWrongKeyException(
          'A recovery key uses only the letters A to Z and the digits 2 to 7.',
        );
      }
      buffer = (buffer << 5) | index;
      bits += 5;
      if (bits >= 8) {
        out.add((buffer >> (bits - 8)) & 255);
        bits -= 8;
        buffer &= (1 << bits) - 1;
      }
    }
    return Uint8List.fromList(out);
  }

  /// True when [text] looks like a recovery key (the format only, not whether
  /// it opens anything).
  static bool looksValid(String text) {
    try {
      parse(text);
      return true;
    } on BackupWrongKeyException {
      return false;
    }
  }
}
