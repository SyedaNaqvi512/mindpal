import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/key_value_store.dart';
import 'package:mindpal/features/backup/models/backup_errors.dart';
import 'package:mindpal/features/backup/models/backup_snapshot.dart';
import 'package:mindpal/features/backup/services/backup_crypto.dart';
import 'package:mindpal/features/backup/services/backup_data_source.dart';
import 'package:mindpal/features/backup/services/backup_key_store.dart';

Map<String, List<Map<String, Object?>>> sampleTables() => {
      'journal_entries': [
        {'id': 1, 'content': 'A hard day', 'mood': 2, 'created_at': '2026-12-01T20:00:00.000', 'updated_at': null},
        {'id': 2, 'content': 'Better today', 'mood': 4, 'created_at': '2026-12-02T20:00:00.000', 'updated_at': '2026-12-02T21:00:00.000'},
      ],
      'reflections': [
        {
          'id': 1, 'entry_id': 1, 'reflection_text': 'I hear you', 'thinking_pattern': 'catastrophizing',
          'server_reflection_id': null, 'created_at': '2026-12-01T20:05:00.000', 'parts_json': '{"a":1}',
          'status': 'accepted', 'source': 'gemini', 'edited': 0, 'rating': 'helpful',
          'rating_reason': null, 'rating_sent': 1,
        },
      ],
      'entry_tags': [
        {'entry_id': 1, 'tag': 'tired'},
        {'entry_id': 1, 'tag': 'worried'},
        {'entry_id': 2, 'tag': 'calm'},
      ],
      'exercise_sessions': [
        {
          'id': 1, 'exercise_id': 'breathing', 'status': 'done', 'entry_id': null,
          'data_json': '{}', 'balanced_thought': null, 'created_at': '2026-12-03T08:00:00.000',
          'updated_at': '2026-12-03T08:05:00.000', 'completed_at': '2026-12-03T08:05:00.000',
        },
        {
          'id': 2, 'exercise_id': 'thought_record', 'status': 'done', 'entry_id': 2,
          'data_json': '{"x":"y"}', 'balanced_thought': 'I did my best', 'created_at': '2026-12-03T09:00:00.000',
          'updated_at': '2026-12-03T09:10:00.000', 'completed_at': '2026-12-03T09:10:00.000',
        },
      ],
      'reflection_messages': [
        {'id': 1, 'entry_id': 1, 'role': 'user', 'content': 'Why?', 'suggestions_json': null, 'created_at': '2026-12-01T20:10:00.000'},
        {'id': 2, 'entry_id': 1, 'role': 'assistant', 'content': 'Because...', 'suggestions_json': '[]', 'created_at': '2026-12-01T20:10:00.001'},
      ],
    };

BackupSnapshot sample({Map<String, String> prefs = const {'theme': 'sky'}}) => BackupSnapshot(
      createdAt: DateTime.utc(2026, 12, 6, 12),
      tables: sampleTables(),
      prefs: prefs,
    );

Map<String, Object?> jsonOf(BackupSnapshot s) =>
    jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>;

class FakeDb implements BackupDb {
  FakeDb([Map<String, List<Map<String, Object?>>>? initial])
      : tables = initial ?? {for (final t in BackupSnapshot.insertOrder) t: []};
  Map<String, List<Map<String, Object?>>> tables;
  int replaced = 0;

  @override
  Future<List<Map<String, Object?>>> readTable(String table) async =>
      (tables[table] ?? []).map((r) => Map<String, Object?>.of(r)).toList();

  @override
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> t) async {
    replaced++;
    tables = {for (final e in t.entries) e.key: e.value.map((r) => Map<String, Object?>.of(r)).toList()};
  }
}

void main() {
  group('BackupSnapshot bytes', () {
    test('round trip keeps every row and setting', () {
      final back = BackupSnapshot.fromBytes(sample().toBytes());
      expect(back.tables, sampleTables());
      expect(back.prefs, {'theme': 'sky'});
      expect(back.createdAt, DateTime.utc(2026, 12, 6, 12));
      expect(back.entryCount, 2);
      expect(back.exerciseCount, 2);
      expect(back.isEmpty, isFalse);
    });

    test('is compressed', () {
      final rows = [
        for (var i = 1; i <= 300; i++)
          {'id': i, 'content': 'I felt tired and worried today. ' * 8, 'mood': 3, 'created_at': '2026-12-01T20:00:00.000'},
      ];
      final big = BackupSnapshot(createdAt: DateTime.utc(2026), tables: {'journal_entries': rows});
      expect(big.toBytes().length, lessThan(jsonEncode(big.toJson()).length ~/ 5));
    });

    test('an empty snapshot is allowed', () {
      final s = BackupSnapshot(createdAt: DateTime.utc(2026), tables: {});
      final back = BackupSnapshot.fromBytes(s.toBytes());
      expect(back.isEmpty, isTrue);
      expect(back.entryCount, 0);
    });

    test('text that is not gzip is refused', () {
      expect(
        () => BackupSnapshot.fromBytes(Uint8List.fromList(utf8.encode('not gzip'))),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('gzip that is not JSON is refused', () {
      expect(
        () => BackupSnapshot.fromBytes(Uint8List.fromList(gzip.encode(utf8.encode('nope')))),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('unicode text survives (Urdu and emoji)', () {
      final s = BackupSnapshot(createdAt: DateTime.utc(2026), tables: {
        'journal_entries': [
          {'id': 1, 'content': 'آج کا دن مشکل تھا 😔', 'mood': 2, 'created_at': '2026-12-01T20:00:00.000'},
        ],
      });
      final back = BackupSnapshot.fromBytes(s.toBytes());
      expect(back.rows('journal_entries').first['content'], 'آج کا دن مشکل تھا 😔');
    });
  });

  group('BackupSnapshot checks', () {
    test('a newer data layout says to update the app', () {
      final j = jsonOf(sample())..['schema'] = 99;
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupUnsupportedException>()));
    });

    test('missing or bad schema is refused', () {
      final j = jsonOf(sample())..remove('schema');
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()));
      expect(() => BackupSnapshot.fromJson('text'), throwsA(isA<BackupFormatException>()));
      expect(() => BackupSnapshot.fromJson(null), throwsA(isA<BackupFormatException>()));
    });

    test('unknown columns are dropped, so nothing unexpected reaches the database', () {
      final j = jsonOf(sample());
      final entries = ((j['tables'] as Map)['journal_entries'] as List);
      (entries.first as Map)['evil; DROP TABLE x'] = 'boo';
      (entries.first as Map)['from_the_future'] = 5;
      final back = BackupSnapshot.fromJson(j);
      expect(back.rows('journal_entries').first.keys, isNot(contains('from_the_future')));
      expect(back.rows('journal_entries').first.keys.every((k) => !k.contains(';')), isTrue);
    });

    test('unknown tables are ignored', () {
      final j = jsonOf(sample());
      (j['tables'] as Map)['sqlite_master'] = [{'id': 1}];
      final back = BackupSnapshot.fromJson(j);
      expect(back.tables.keys, BackupSnapshot.insertOrder);
    });

    test('a missing table counts as empty (older backups)', () {
      final j = jsonOf(sample());
      (j['tables'] as Map).remove('exercise_sessions');
      (j['tables'] as Map).remove('reflection_messages');
      final back = BackupSnapshot.fromJson(j);
      expect(back.rows('exercise_sessions'), isEmpty);
      expect(back.entryCount, 2);
    });

    test('a required value that is missing is refused', () {
      final j = jsonOf(sample());
      ((j['tables'] as Map)['journal_entries'] as List).first.remove('content');
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()));
    });

    test('a value of the wrong kind is refused', () {
      final j = jsonOf(sample());
      (((j['tables'] as Map)['journal_entries'] as List).first as Map)['mood'] = [1];
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()));
    });

    test('a reflection that points to a missing entry is refused', () {
      final j = jsonOf(sample());
      (((j['tables'] as Map)['reflections'] as List).first as Map)['entry_id'] = 99;
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()));
    });

    test('a tag, exercise and message that point to a missing entry are refused', () {
      for (final table in ['entry_tags', 'exercise_sessions', 'reflection_messages']) {
        final j = jsonOf(sample());
        // exercise row 2 and the first of the others point to entries; set one to 99
        final list = (j['tables'] as Map)[table] as List;
        (list.last as Map)['entry_id'] = 99;
        expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()), reason: table);
      }
    });

    test('an exercise without an entry is fine', () {
      final back = BackupSnapshot.fromJson(jsonOf(sample()));
      expect(back.rows('exercise_sessions').first['entry_id'], isNull);
    });

    test('repeated ids are refused', () {
      final j = jsonOf(sample());
      (((j['tables'] as Map)['journal_entries'] as List).last as Map)['id'] = 1;
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()));
    });

    test('the same tag twice on one entry is refused', () {
      final j = jsonOf(sample());
      ((j['tables'] as Map)['entry_tags'] as List).add({'entry_id': 1, 'tag': 'tired'});
      expect(() => BackupSnapshot.fromJson(j), throwsA(isA<BackupFormatException>()));
    });

    test('settings: odd entries are dropped, wrong kinds refused', () {
      final j = jsonOf(sample(prefs: {'theme': 'rose', '': 'x', 'k' * 65: 'x', 'long': 'v' * 300}));
      final back = BackupSnapshot.fromJson(j);
      expect(back.prefs, {'theme': 'rose'});

      final bad = jsonOf(sample())..['prefs'] = {'theme': 5};
      expect(() => BackupSnapshot.fromJson(bad), throwsA(isA<BackupFormatException>()));
    });

    test('write order puts entries first and clears them last', () {
      expect(BackupSnapshot.insertOrder.first, 'journal_entries');
      expect(BackupSnapshot.deleteOrder.last, 'journal_entries');
      expect(BackupSnapshot.deleteOrder.toSet(), BackupSnapshot.insertOrder.toSet());
    });
  });

  group('BackupDataService', () {
    test('create reads every table and the settings', () async {
      final db = FakeDb(sampleTables());
      final service = BackupDataService(
        db: db,
        readPrefs: () async => {'theme': 'midnight'},
        clock: () => DateTime.utc(2026, 12, 6),
      );
      final snap = await service.create();
      expect(snap.tables, sampleTables());
      expect(snap.prefs, {'theme': 'midnight'});
      expect(snap.createdAt, DateTime.utc(2026, 12, 6));
    });

    test('restore replaces what is on the phone and applies settings', () async {
      final db = FakeDb({
        ...{for (final t in BackupSnapshot.insertOrder) t: <Map<String, Object?>>[]},
        'journal_entries': [
          {'id': 9, 'content': 'old local entry', 'mood': 3, 'created_at': 'x'},
        ],
      });
      Map<String, String>? applied;
      final service = BackupDataService(db: db, applyPrefs: (p) async => applied = p);

      await service.restore(sample());

      expect(db.replaced, 1);
      expect(db.tables['journal_entries']!.map((r) => r['id']), [1, 2]);
      expect(applied, {'theme': 'sky'});
    });

    test('restore without settings does not call applyPrefs', () async {
      var called = false;
      final service = BackupDataService(db: FakeDb(), applyPrefs: (_) async => called = true);
      await service.restore(sample(prefs: const {}));
      expect(called, isFalse);
    });

    test('hasLocalData is false for an empty phone and true with entries or exercises', () async {
      expect(await BackupDataService(db: FakeDb()).hasLocalData(), isFalse);
      expect(await BackupDataService(db: FakeDb(sampleTables())).hasLocalData(), isTrue);
      final onlyExercise = FakeDb({
        for (final t in BackupSnapshot.insertOrder) t: <Map<String, Object?>>[],
        'exercise_sessions': [sampleTables()['exercise_sessions']!.first],
      });
      expect(await BackupDataService(db: onlyExercise).hasLocalData(), isTrue);
    });

    test('a full cycle: phone data, encrypted file, new phone', () async {
      const crypto = BackupCrypto(iterations: 1000, minIterations: 1000);
      const account = '11111111-aaaa-4aaa-8aaa-111111111111';

      // Old phone.
      final oldPhone = BackupDataService(db: FakeDb(sampleTables()), readPrefs: () async => {'theme': 'sky'});
      final snap = await oldPhone.create();
      final made = await crypto.createKeys(accountId: account, passphrase: 'blue-door-cloud-17');
      final file = await crypto.seal(
        plaintext: snap.toBytes(), accountId: account, keys: made.keys, schema: BackupSnapshot.schema);

      // New phone, empty. Restore with the recovery key.
      final newDb = FakeDb();
      Map<String, String>? prefs;
      final newPhone = BackupDataService(db: newDb, applyPrefs: (p) async => prefs = p);
      final opened = await crypto.openWithRecoveryKey(
        file: file, accountId: account, recoveryKey: made.recoveryKey);
      await newPhone.restore(BackupSnapshot.fromBytes(opened.plaintext));

      expect(newDb.tables, sampleTables());
      expect(prefs, {'theme': 'sky'});
    });
  });

  group('BackupKeyStore', () {
    const account = '11111111-aaaa-4aaa-8aaa-111111111111';
    const other = '22222222-bbbb-4bbb-8bbb-222222222222';

    BackupKeys keys(int v) => BackupKeys(
          dek: Uint8List.fromList(List.filled(32, v)),
          slots: {'passphrase': {'salt': 'x'}, 'recovery': {'salt': 'y'}},
        );

    test('keeps keys per account', () async {
      final store = BackupKeyStore(MemoryKeyValueStore());
      await store.save(account, keys(1));
      await store.save(other, keys(2));
      expect((await store.load(account))!.dek.first, 1);
      expect((await store.load(other))!.dek.first, 2);
      expect((await store.load(account))!.slots['passphrase'], {'salt': 'x'});
    });

    test('nothing saved gives null', () async {
      expect(await BackupKeyStore(MemoryKeyValueStore()).load(account), isNull);
    });

    test('a damaged saved key gives null instead of crashing', () async {
      final mem = MemoryKeyValueStore();
      mem.data['backup_dek__$account'] = '!!!not base64!!!';
      mem.data['backup_slots__$account'] = '{}';
      expect(await BackupKeyStore(mem).load(account), isNull);

      mem.data['backup_dek__$account'] = base64Encode([1, 2, 3]); // wrong length
      expect(await BackupKeyStore(mem).load(account), isNull);

      mem.data['backup_dek__$account'] = base64Encode(List.filled(32, 1));
      mem.data['backup_slots__$account'] = 'not json';
      expect(await BackupKeyStore(mem).load(account), isNull);
    });

    test('remembers the revision and time per account', () async {
      final store = BackupKeyStore(MemoryKeyValueStore());
      expect(await store.loadRevision(account), 0);
      expect(await store.loadLastBackupAt(account), isNull);
      final at = DateTime.utc(2026, 12, 6, 10);
      await store.saveBackupState(account, revision: 4, at: at);
      expect(await store.loadRevision(account), 4);
      final back = await store.loadLastBackupAt(account);
      expect(back, at.toLocal());
      expect(back!.isUtc, isFalse); // shown in the phone's own time zone
      expect(await store.loadRevision(other), 0);
    });

    test('delete removes everything of one account only', () async {
      final store = BackupKeyStore(MemoryKeyValueStore());
      await store.save(account, keys(1));
      await store.save(other, keys(2));
      await store.saveBackupState(account, revision: 2, at: DateTime.utc(2026));
      await store.delete(account);
      expect(await store.load(account), isNull);
      expect(await store.loadRevision(account), 0);
      expect(await store.load(other), isNotNull);
    });
  });
}
