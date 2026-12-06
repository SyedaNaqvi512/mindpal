import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../models/backup_errors.dart';
import 'recovery_key.dart';

/// The keys of one account's backup. [dek] is the random key that encrypts the
/// data. [slots] hold that key locked twice: once with the passphrase and once
/// with the recovery key. Either one can unlock it. Slots are safe to store on the
/// server (they are inside every backup file); the [dek] stays on the phone.
class BackupKeys {
  const BackupKeys({required this.dek, required this.slots});
  final Uint8List dek;
  final Map<String, dynamic> slots;
}

/// Keys made for the first backup, with the recovery key to show the person once.
class NewBackupKeys {
  const NewBackupKeys({required this.keys, required this.recoveryKey});
  final BackupKeys keys;
  final String recoveryKey;
}

/// A backup opened with a passphrase or recovery key.
class OpenedBackup {
  const OpenedBackup({required this.plaintext, required this.keys, required this.header});
  final Uint8List plaintext;
  final BackupKeys keys;
  final BackupHeader header;
}

/// What is written in the open part of a backup file. Nothing private is here.
class BackupHeader {
  const BackupHeader({
    required this.formatVersion,
    required this.account,
    required this.created,
    required this.schema,
    required this.slots,
  });
  final int formatVersion;
  final String account;
  final DateTime created;
  final int schema;
  final Map<String, dynamic> slots;
}

/// Encrypts and decrypts backup files.
///
/// File layout (all numbers big-endian):
///   4 bytes  "MPBK"
///   1 byte   format version (1)
///   4 bytes  header length
///   n bytes  header, JSON (account, date, key slots, key settings)
///   12 bytes nonce
///   rest     AES-256-GCM ciphertext followed by the 16-byte tag
/// The first three parts and the header are also authenticated by the tag, so a
/// changed header makes the file fail to open.
///
/// The passphrase is stretched with PBKDF2-HMAC-SHA512. The number of rounds is
/// written into the file, so it can be raised later without breaking old backups.
/// The recovery key already has 160 random bits, so it needs only HKDF.
class BackupCrypto {
  const BackupCrypto({
    this.iterations = defaultIterations,
    this.minIterations = 100000,
    this.maxIterations = 3000000,
  });

  /// OWASP 2023 advice for PBKDF2-HMAC-SHA512 is 210,000 rounds.
  static const int defaultIterations = 210000;
  static const int formatVersion = 1;
  static const int minPassphraseLength = 10;

  /// Rounds used for new passphrase slots.
  final int iterations;

  /// A file asking for fewer or more rounds than this is refused, so a tampered
  /// file can not make the phone work for minutes or protect nothing.
  final int minIterations;
  final int maxIterations;

  static const List<int> _magic = [0x4D, 0x50, 0x42, 0x4B]; // MPBK
  static const int _nonceLength = 12;
  static const int _tagLength = 16;
  static const int _maxHeaderLength = 64 * 1024;
  static const int _prefixLength = 4 + 1 + 4;

  // ---------- passphrase rules ----------

  /// Null when the passphrase is acceptable, otherwise what to tell the person.
  static String? passphraseProblem(String passphrase) {
    if (passphrase.length < minPassphraseLength) {
      return 'Use at least $minPassphraseLength characters.';
    }
    if (passphrase.trim().isEmpty) {
      return 'The passphrase can not be only spaces.';
    }
    if (passphrase.split('').toSet().length < 4) {
      return 'Use a passphrase with more different characters.';
    }
    return null;
  }

  // ---------- keys ----------

  /// Makes the keys for a first backup.
  Future<NewBackupKeys> createKeys({
    required String accountId,
    required String passphrase,
  }) async {
    final problem = passphraseProblem(passphrase);
    if (problem != null) throw BackupException(problem);

    final dek = _random(32);
    final recoveryBytes = RecoveryKey.generate();

    final slots = <String, dynamic>{
      'passphrase': await _wrapWithPassphrase(dek, accountId, passphrase),
      'recovery': await _wrapWithRecovery(dek, accountId, recoveryBytes),
    };

    return NewBackupKeys(
      keys: BackupKeys(dek: dek, slots: slots),
      recoveryKey: RecoveryKey.format(recoveryBytes),
    );
  }

  /// Unlocks the data key with the passphrase.
  Future<Uint8List> unlockWithPassphrase({
    required Map<String, dynamic> slots,
    required String accountId,
    required String passphrase,
  }) async {
    final slot = _slot(slots, 'passphrase');
    final iterations = _int(slot['iterations']);
    if (iterations < minIterations || iterations > maxIterations) {
      throw const BackupFormatException();
    }
    final kek = await _passphraseKey(passphrase, _b64(slot['salt']), iterations);
    return _unwrap(slot, 'passphrase', accountId, kek);
  }

  /// Unlocks the data key with the recovery key (text as the person typed it).
  Future<Uint8List> unlockWithRecoveryKey({
    required Map<String, dynamic> slots,
    required String accountId,
    required String recoveryKey,
  }) async {
    final bytes = RecoveryKey.parse(recoveryKey);
    final slot = _slot(slots, 'recovery');
    final kek = await _recoveryKey(bytes, _b64(slot['salt']));
    return _unwrap(slot, 'recovery', accountId, kek);
  }

  /// A new passphrase for the same backup. The data key and the recovery key stay
  /// the same, so the saved recovery key keeps working.
  Future<BackupKeys> changePassphrase({
    required BackupKeys keys,
    required String accountId,
    required String newPassphrase,
  }) async {
    final problem = passphraseProblem(newPassphrase);
    if (problem != null) throw BackupException(problem);
    final slots = Map<String, dynamic>.of(keys.slots);
    slots['passphrase'] = await _wrapWithPassphrase(keys.dek, accountId, newPassphrase);
    return BackupKeys(dek: keys.dek, slots: slots);
  }

  // ---------- files ----------

  /// Encrypts [plaintext] into a backup file.
  Future<Uint8List> seal({
    required Uint8List plaintext,
    required String accountId,
    required BackupKeys keys,
    required int schema,
    DateTime? now,
  }) async {
    final header = <String, dynamic>{
      'v': formatVersion,
      'account': accountId,
      'created': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'schema': schema,
      'payload': {'cipher': 'aes-256-gcm'},
      'slots': keys.slots,
    };
    final headerBytes = utf8.encode(jsonEncode(header));

    final prefix = BytesBuilder(copy: false)
      ..add(_magic)
      ..addByte(formatVersion)
      ..add(_u32(headerBytes.length))
      ..add(headerBytes);
    final prefixBytes = prefix.toBytes();

    final nonce = _random(_nonceLength);
    final box = await AesGcm.with256bits().encrypt(
      plaintext,
      secretKey: SecretKey(keys.dek),
      nonce: nonce,
      aad: prefixBytes,
    );

    return (BytesBuilder(copy: false)
          ..add(prefixBytes)
          ..add(nonce)
          ..add(box.cipherText)
          ..add(box.mac.bytes))
        .toBytes();
  }

  /// Reads the open part of a file without any key. Throws
  /// [BackupFormatException] or [BackupUnsupportedException].
  BackupHeader readHeader(Uint8List file) => _parse(file).header;

  /// Decrypts a file with the data key.
  Future<Uint8List> open({
    required Uint8List file,
    required Uint8List dek,
    String? expectedAccount,
  }) async {
    final parsed = _parse(file);
    if (expectedAccount != null && parsed.header.account != expectedAccount) {
      throw const BackupWrongAccountException();
    }
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(parsed.cipherText, nonce: parsed.nonce, mac: Mac(parsed.tag)),
        secretKey: SecretKey(dek),
        aad: parsed.prefix,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const BackupFormatException();
    }
  }

  /// Opens a file with the passphrase. Returns the data and the keys, so the phone
  /// can keep backing up without asking again.
  Future<OpenedBackup> openWithPassphrase({
    required Uint8List file,
    required String accountId,
    required String passphrase,
  }) async {
    final header = _parse(file).header;
    if (header.account != accountId) throw const BackupWrongAccountException();
    final dek = await unlockWithPassphrase(
      slots: header.slots,
      accountId: accountId,
      passphrase: passphrase,
    );
    final plain = await open(file: file, dek: dek, expectedAccount: accountId);
    return OpenedBackup(
      plaintext: plain,
      keys: BackupKeys(dek: dek, slots: header.slots),
      header: header,
    );
  }

  /// Opens a file with the recovery key.
  Future<OpenedBackup> openWithRecoveryKey({
    required Uint8List file,
    required String accountId,
    required String recoveryKey,
  }) async {
    final header = _parse(file).header;
    if (header.account != accountId) throw const BackupWrongAccountException();
    final dek = await unlockWithRecoveryKey(
      slots: header.slots,
      accountId: accountId,
      recoveryKey: recoveryKey,
    );
    final plain = await open(file: file, dek: dek, expectedAccount: accountId);
    return OpenedBackup(
      plaintext: plain,
      keys: BackupKeys(dek: dek, slots: header.slots),
      header: header,
    );
  }

  // ---------- slots ----------

  Future<Map<String, dynamic>> _wrapWithPassphrase(
    Uint8List dek,
    String accountId,
    String passphrase,
  ) async {
    final salt = _random(16);
    final kek = await _passphraseKey(passphrase, salt, iterations);
    final wrapped = await _wrap(dek, 'passphrase', accountId, kek);
    return {
      'kdf': 'pbkdf2-hmac-sha512',
      'iterations': iterations,
      'salt': base64Encode(salt),
      ...wrapped,
    };
  }

  Future<Map<String, dynamic>> _wrapWithRecovery(
    Uint8List dek,
    String accountId,
    Uint8List recoveryBytes,
  ) async {
    final salt = _random(16);
    final kek = await _recoveryKey(recoveryBytes, salt);
    final wrapped = await _wrap(dek, 'recovery', accountId, kek);
    return {
      'kdf': 'hkdf-sha256',
      'salt': base64Encode(salt),
      ...wrapped,
    };
  }

  static List<int> _slotAad(String name, String accountId) =>
      utf8.encode('mindpal-backup-slot-v1|$name|$accountId');

  Future<Map<String, dynamic>> _wrap(
    Uint8List dek,
    String name,
    String accountId,
    Uint8List kek,
  ) async {
    final nonce = _random(_nonceLength);
    final box = await AesGcm.with256bits().encrypt(
      dek,
      secretKey: SecretKey(kek),
      nonce: nonce,
      aad: _slotAad(name, accountId),
    );
    return {
      'nonce': base64Encode(nonce),
      'wrapped': base64Encode([...box.cipherText, ...box.mac.bytes]),
    };
  }

  Future<Uint8List> _unwrap(
    Map<String, dynamic> slot,
    String name,
    String accountId,
    Uint8List kek,
  ) async {
    final nonce = _b64(slot['nonce']);
    final wrapped = _b64(slot['wrapped']);
    if (nonce.length != _nonceLength || wrapped.length != 32 + _tagLength) {
      throw const BackupFormatException();
    }
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(
          wrapped.sublist(0, wrapped.length - _tagLength),
          nonce: nonce,
          mac: Mac(wrapped.sublist(wrapped.length - _tagLength)),
        ),
        secretKey: SecretKey(kek),
        aad: _slotAad(name, accountId),
      );
      if (clear.length != 32) throw const BackupFormatException();
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const BackupWrongKeyException();
    }
  }

  // ---------- key derivation ----------

  /// PBKDF2 runs in its own isolate so the screen does not freeze while it works.
  Future<Uint8List> _passphraseKey(String passphrase, Uint8List salt, int rounds) =>
      Isolate.run(() => _pbkdf2(passphrase, salt, rounds));

  static Future<Uint8List> _pbkdf2(String passphrase, Uint8List salt, int rounds) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha512(),
      iterations: rounds,
      bits: 256,
    ).deriveKeyFromPassword(password: passphrase, nonce: salt);
    return Uint8List.fromList(await key.extractBytes());
  }

  Future<Uint8List> _recoveryKey(Uint8List recoveryBytes, Uint8List salt) async {
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(recoveryBytes),
      nonce: salt,
      info: utf8.encode('mindpal-backup-recovery-v1'),
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  // ---------- file parsing ----------

  _ParsedFile _parse(Uint8List file) {
    if (file.length < _prefixLength + _nonceLength + _tagLength) {
      throw const BackupFormatException();
    }
    for (var i = 0; i < _magic.length; i++) {
      if (file[i] != _magic[i]) throw const BackupFormatException();
    }
    final version = file[4];
    if (version > formatVersion) throw const BackupUnsupportedException();
    if (version < 1) throw const BackupFormatException();

    final headerLength = ByteData.sublistView(file, 5, 9).getUint32(0, Endian.big);
    if (headerLength == 0 || headerLength > _maxHeaderLength) {
      throw const BackupFormatException();
    }
    final headerEnd = _prefixLength + headerLength;
    if (file.length < headerEnd + _nonceLength + _tagLength) {
      throw const BackupFormatException();
    }

    final Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(utf8.decode(file.sublist(_prefixLength, headerEnd)));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      json = decoded;
    } on FormatException {
      throw const BackupFormatException();
    }

    final slots = json['slots'];
    final account = json['account'];
    final created = DateTime.tryParse('${json['created']}');
    final schema = json['schema'];
    if (slots is! Map<String, dynamic> ||
        account is! String ||
        created == null ||
        schema is! int ||
        json['v'] != version) {
      throw const BackupFormatException();
    }

    final bodyStart = headerEnd;
    return _ParsedFile(
      header: BackupHeader(
        formatVersion: version,
        account: account,
        created: created,
        schema: schema,
        slots: slots,
      ),
      prefix: Uint8List.sublistView(file, 0, headerEnd),
      nonce: Uint8List.sublistView(file, bodyStart, bodyStart + _nonceLength),
      cipherText: Uint8List.sublistView(file, bodyStart + _nonceLength, file.length - _tagLength),
      tag: Uint8List.sublistView(file, file.length - _tagLength),
    );
  }

  // ---------- small helpers ----------

  static Map<String, dynamic> _slot(Map<String, dynamic> slots, String name) {
    final slot = slots[name];
    if (slot is! Map<String, dynamic>) throw const BackupFormatException();
    return slot;
  }

  static int _int(Object? v) {
    if (v is int) return v;
    throw const BackupFormatException();
  }

  static Uint8List _b64(Object? v) {
    if (v is! String) throw const BackupFormatException();
    try {
      return Uint8List.fromList(base64Decode(v));
    } on FormatException {
      throw const BackupFormatException();
    }
  }

  static Uint8List _u32(int n) {
    final d = ByteData(4)..setUint32(0, n, Endian.big);
    return d.buffer.asUint8List();
  }

  static final Random _rng = Random.secure();

  static Uint8List _random(int n) =>
      Uint8List.fromList(List<int>.generate(n, (_) => _rng.nextInt(256)));
}

class _ParsedFile {
  const _ParsedFile({
    required this.header,
    required this.prefix,
    required this.nonce,
    required this.cipherText,
    required this.tag,
  });
  final BackupHeader header;
  final Uint8List prefix;
  final Uint8List nonce;
  final Uint8List cipherText;
  final Uint8List tag;
}
