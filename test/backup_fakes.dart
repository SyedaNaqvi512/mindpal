import 'dart:typed_data';

import 'package:mindpal/core/key_value_store.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/models/backup_snapshot.dart';
import 'package:mindpal/features/backup/services/backup_api.dart';
import 'package:mindpal/features/backup/services/backup_crypto.dart';
import 'package:mindpal/features/backup/services/backup_data_source.dart';
import 'package:mindpal/features/backup/services/backup_key_store.dart';
import 'package:mindpal/features/backup/services/backup_service.dart';

const accA = '11111111-aaaa-4aaa-8aaa-111111111111';
const accB = '22222222-bbbb-4bbb-8bbb-222222222222';
const goodPass = 'blue-door-cloud-17';

/// Few rounds so tests are quick.
const fastCrypto = BackupCrypto(iterations: 1000, minIterations: 1000);

/// Behaves like the server of Part 13a: one backup, a revision, conflicts.
class FakeBackupApi implements BackupApi {
  Uint8List? bytes;
  int revision = 0;
  DateTime? updatedAt;
  Object? failNext;
  int uploads = 0;

  void _maybeFail() {
    final f = failNext;
    if (f != null) {
      failNext = null;
      throw f;
    }
  }

  @override
  Future<RemoteBackupInfo> info() async {
    _maybeFail();
    final b = bytes;
    if (b == null) return RemoteBackupInfo.none;
    return RemoteBackupInfo(
      exists: true,
      revision: revision,
      schemaVersion: 1,
      sizeBytes: b.length,
      updatedAt: updatedAt,
    );
  }

  @override
  Future<RemoteBackupFile?> download() async {
    _maybeFail();
    final b = bytes;
    return b == null ? null : RemoteBackupFile(revision: revision, bytes: Uint8List.fromList(b));
  }

  @override
  Future<UploadedBackup> upload(
    Uint8List data, {
    required int expectedRevision,
    required int schemaVersion,
  }) async {
    _maybeFail();
    if (expectedRevision != revision) throw BackupConflictException(revision);
    bytes = Uint8List.fromList(data);
    revision++;
    uploads++;
    updatedAt = DateTime.now();
    return UploadedBackup(revision: revision, updatedAt: updatedAt!);
  }

  @override
  Future<void> delete() async {
    _maybeFail();
    bytes = null;
    revision = 0;
    updatedAt = null;
  }
}

Map<String, List<Map<String, Object?>>> sampleBackupTables() => {
      'journal_entries': [
        {'id': 1, 'content': 'A hard day', 'mood': 2, 'created_at': '2026-12-01T20:00:00.000'},
        {'id': 2, 'content': 'Better today', 'mood': 4, 'created_at': '2026-12-02T20:00:00.000'},
      ],
      'reflections': [
        {'id': 1, 'entry_id': 1, 'reflection_text': 'I hear you', 'created_at': '2026-12-01T20:05:00.000'},
      ],
      'entry_tags': [
        {'entry_id': 1, 'tag': 'tired'},
      ],
      'exercise_sessions': [
        {
          'id': 1, 'exercise_id': 'breathing', 'status': 'done', 'data_json': '{}',
          'created_at': '2026-12-03T08:00:00.000', 'updated_at': '2026-12-03T08:05:00.000',
        },
      ],
      'reflection_messages': [
        {'id': 1, 'entry_id': 1, 'role': 'user', 'content': 'Why?', 'created_at': '2026-12-01T20:10:00.000'},
      ],
    };

class FakeBackupDb implements BackupDb {
  FakeBackupDb([Map<String, List<Map<String, Object?>>>? initial])
      : tables = {
          for (final t in BackupSnapshot.insertOrder) t: <Map<String, Object?>>[],
          ...?initial,
        };

  Map<String, List<Map<String, Object?>>> tables;
  int replaced = 0;

  @override
  Future<List<Map<String, Object?>>> readTable(String table) async =>
      (tables[table] ?? []).map((r) => Map<String, Object?>.of(r)).toList();

  @override
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> t) async {
    replaced++;
    tables = {
      for (final e in t.entries) e.key: e.value.map((r) => Map<String, Object?>.of(r)).toList(),
    };
  }
}

/// One phone: its own database, key storage and settings.
class FakePhone {
  FakePhone(this.api, {this.account = accA, FakeBackupDb? db, Map<String, String>? prefs})
      : db = db ?? FakeBackupDb(),
        kv = MemoryKeyValueStore(),
        prefs = prefs ?? {} {
    keyStore = BackupKeyStore(kv);
    service = BackupService(
      accountId: account,
      api: api,
      data: BackupDataService(
        db: this.db,
        readPrefs: () async => Map<String, String>.of(this.prefs),
        applyPrefs: (p) async => this.prefs = Map<String, String>.of(p),
      ),
      keyStore: keyStore,
      crypto: fastCrypto,
    );
  }

  final FakeBackupApi api;
  final String account;
  final FakeBackupDb db;
  final MemoryKeyValueStore kv;
  Map<String, String> prefs;
  late final BackupKeyStore keyStore;
  late final BackupService service;

  /// Turns backup on with [goodPass]; returns the recovery key.
  Future<String> setUp({int replaceRevision = 0}) async {
    final keys = await service.prepare(goodPass);
    await service.activate(keys, replaceRevision: replaceRevision);
    return keys.recoveryKey;
  }
}
