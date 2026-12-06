import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../../core/database/database_service.dart';
import '../models/backup_snapshot.dart';

/// The part of the database the backup needs. The phone uses [SqfliteBackupDb];
/// tests use a fake.
abstract class BackupDb {
  Future<List<Map<String, Object?>>> readTable(String table);

  /// Clears every backup table and writes [tables] in one transaction. If anything
  /// fails, nothing changes.
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> tables);
}

class SqfliteBackupDb implements BackupDb {
  SqfliteBackupDb({Future<Database> Function()? open})
      : _open = open ?? (() => DatabaseService.database);

  final Future<Database> Function() _open;

  static const Map<String, String> _order = {
    'journal_entries': 'id',
    'reflections': 'id',
    'entry_tags': 'entry_id, tag',
    'exercise_sessions': 'id',
    'reflection_messages': 'id',
  };

  Future<Database> _db() async {
    // These two tables are made by an upgrade; a database kept open across a
    // hot restart may not have them yet.
    await DatabaseService.ensureExerciseTable();
    await DatabaseService.ensureChatTable();
    return _open();
  }

  @override
  Future<List<Map<String, Object?>>> readTable(String table) async {
    final db = await _db();
    final rows = await db.query(table, orderBy: _order[table]);
    return rows.map((r) => Map<String, Object?>.of(r)).toList();
  }

  @override
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> tables) async {
    final db = await _db();
    await db.transaction((txn) async {
      for (final table in BackupSnapshot.deleteOrder) {
        await txn.delete(table);
      }
      final batch = txn.batch();
      for (final table in BackupSnapshot.insertOrder) {
        for (final row in tables[table] ?? const <Map<String, Object?>>[]) {
          batch.insert(table, row);
        }
      }
      await batch.commit(noResult: true);
    });
  }
}

/// Reads this account's data into a [BackupSnapshot] and writes one back.
///
/// [readPrefs] and [applyPrefs] connect the few settings that travel with a
/// backup (theme and similar). The backup screen supplies them.
class BackupDataService {
  BackupDataService({
    required this.db,
    this.readPrefs,
    this.applyPrefs,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final BackupDb db;
  final Future<Map<String, String>> Function()? readPrefs;
  final Future<void> Function(Map<String, String> prefs)? applyPrefs;
  final DateTime Function() _clock;

  Future<BackupSnapshot> create() async {
    final tables = <String, List<Map<String, Object?>>>{};
    for (final table in BackupSnapshot.insertOrder) {
      tables[table] = await db.readTable(table);
    }
    return BackupSnapshot(
      createdAt: _clock(),
      tables: tables,
      prefs: await readPrefs?.call() ?? const {},
    );
  }

  /// True when this phone already holds journal entries or exercises for the
  /// account, so a restore would replace them.
  Future<bool> hasLocalData() async {
    final entries = await db.readTable('journal_entries');
    if (entries.isNotEmpty) return true;
    final sessions = await db.readTable('exercise_sessions');
    return sessions.isNotEmpty;
  }

  /// Replaces this account's data with the snapshot. Ask the person first:
  /// this removes what is on the phone now.
  Future<void> restore(BackupSnapshot snapshot) async {
    await db.replaceAll(snapshot.tables);
    final apply = applyPrefs;
    if (apply != null && snapshot.prefs.isNotEmpty) {
      await apply(snapshot.prefs);
    }
  }
}
