import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../search_text.dart';
import 'legacy_files.dart';

class DatabaseService {
  // Before accounts had their own space there was one database for the whole
  // phone. These names are only used to find it and give it to an account.
  static const String _legacyDatabaseName = 'mindpal.db';
  static const String _legacyKeyName = 'mindpal_database_key';
  static const int _databaseVersion = 6;

  /// The account whose database is open (see UserScope). Each account has its
  /// own file and its own key, so accounts never see each other's journal.
  static String? _userId;

  static String _requireUser() {
    final id = _userId;
    if (id == null) throw StateError('No account is signed in.');
    return id;
  }

  static String _databaseNameFor(String id) => 'mindpal_$id.db';
  static String _keyNameFor(String id) => 'mindpal_database_key_$id';

  static String get _databaseName => _databaseNameFor(_requireUser());
  static String get _databaseKeyName => _keyNameFor(_requireUser());

  // resetOnError: false. With the default (true), one failed read of secure
  // storage erases the saved database key for good, and the encrypted journal
  // on the phone can never be opened again.
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  static Database? _database;
  static Future<Database>? _opening;

  /// Returns the database instance. Callers that arrive while it is opening
  /// share the same open, so the key is never created twice.
  static Future<Database> get database async {
    final open = _database;
    if (open != null) {
      return open;
    }

    final opening = _opening ??= _openDatabase();
    try {
      _database = await opening;
      return _database!;
    } finally {
      _opening = null;
    }
  }

  /// Opens the encrypted MindPal database.
  static Future<Database> _openDatabase() async {
    final databaseKey = await _getOrCreateDatabaseKey();
    final databasesPath = await getDatabasesPath();
    final databasePath = '$databasesPath/$_databaseName';

    try {
      return await _open(databasePath, databaseKey);
    } catch (e) {
      // "file is not a database": the file on the phone was encrypted with a
      // different key than the one in secure storage, so it can never be read.
      // Start a fresh database instead of failing every save.
      final m = e.toString().toLowerCase();
      final unreadable = m.contains('file is not a database') ||
          m.contains('code 26') ||
          m.contains('notadatabase');
      if (!unreadable) rethrow;
      await deleteDatabase(databasePath);
      return _open(databasePath, databaseKey);
    }
  }

  static Future<Database> _open(String databasePath, String databaseKey) {
    return openDatabase(
      databasePath,
      password: databaseKey,
      version: _databaseVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE journal_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            content TEXT NOT NULL,
            mood INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT
          )
        ''');

        await _createReflectionsTable(db);
        await _createTagsTable(db);
        await _createIndexes(db);
        await _createExerciseTable(db);
        await _createChatTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createReflectionsTable(db);
        }

        if (oldVersion < 3) {
          await db.execute(
            'ALTER TABLE journal_entries ADD COLUMN updated_at TEXT',
          );
          await _createTagsTable(db);
          await _createIndexes(db);
        }

        if (oldVersion >= 2 && oldVersion < 4) {
          await _addReflectionColumns(db);
        }

        if (oldVersion < 5) {
          await _createExerciseTable(db);
        }

        if (oldVersion < 6) {
          await _createChatTable(db);
        }
      },
    );
  }

  /// Creates the reflections table.
  static Future<void> _createReflectionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE reflections (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL,
        reflection_text TEXT NOT NULL,
        thinking_pattern TEXT,
        server_reflection_id TEXT,
        created_at TEXT NOT NULL,
        parts_json TEXT,
        status TEXT NOT NULL DEFAULT 'accepted',
        source TEXT NOT NULL DEFAULT 'unknown',
        edited INTEGER NOT NULL DEFAULT 0,
        rating TEXT,
        rating_reason TEXT,
        rating_sent INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (entry_id)
          REFERENCES journal_entries (id)
          ON DELETE CASCADE
      )
    ''');
  }

  /// Creates the exercise sessions table (SRS 3.5). Answers are stored in this
  /// encrypted database and are removed with an entry or with the account.
  static Future<void> _createExerciseTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS exercise_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exercise_id TEXT NOT NULL,
        status TEXT NOT NULL,
        entry_id INTEGER,
        data_json TEXT NOT NULL,
        balanced_thought TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        completed_at TEXT,
        FOREIGN KEY (entry_id)
          REFERENCES journal_entries (id)
          ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_exercise_status ON exercise_sessions (status, updated_at)',
    );
  }

  /// Makes sure the exercise table exists. The normal upgrade does this, but a
  /// database that stayed open across a hot restart is not upgraded, so the
  /// exercise code calls this before it reads or writes.
  static Future<void> ensureExerciseTable() async {
    final db = await database;
    await _createExerciseTable(db);
  }

  /// Creates the table for the follow-up conversation (Part 3). Messages are
  /// stored in this encrypted database and are removed with an entry, with the
  /// reflection, or with the account.
  static Future<void> _createChatTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS reflection_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        suggestions_json TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (entry_id)
          REFERENCES journal_entries (id)
          ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_entry ON reflection_messages (entry_id, id)',
    );
  }

  /// Same safety net as the exercise table, for a database kept open across a
  /// hot restart.
  static Future<void> ensureChatTable() async {
    final db = await database;
    await _createChatTable(db);
  }

  /// All messages of an entry's conversation, oldest first.
  static Future<List<Map<String, dynamic>>> getChatMessages(int entryId) async {
    final db = await database;
    return db.query(
      'reflection_messages',
      where: 'entry_id = ?',
      whereArgs: [entryId],
      orderBy: 'id ASC',
    );
  }

  /// Saves one question and its answer together, so a conversation never has
  /// a question without an answer.
  static Future<void> addChatPair(
    int entryId, {
    required String user,
    required String assistant,
    String? suggestionsJson,
  }) async {
    final db = await database;
    final now = DateTime.now();
    await db.transaction((txn) async {
      await txn.insert('reflection_messages', {
        'entry_id': entryId,
        'role': 'user',
        'content': user,
        'created_at': now.toIso8601String(),
      });
      await txn.insert('reflection_messages', {
        'entry_id': entryId,
        'role': 'assistant',
        'content': assistant,
        'suggestions_json': suggestionsJson,
        'created_at': now.add(const Duration(milliseconds: 1)).toIso8601String(),
      });
    });
  }

  /// Deletes the conversation of one entry. The entry and reflection stay.
  static Future<void> deleteChat(int entryId) async {
    final db = await database;
    await db.delete('reflection_messages', where: 'entry_id = ?', whereArgs: [entryId]);
  }

  /// The text of one entry, or null.
  static Future<String?> getEntryContent(int entryId) async {
    final db = await database;
    final rows = await db.query(
      'journal_entries',
      columns: ['content'],
      where: 'id = ?',
      whereArgs: [entryId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['content'] as String?;
  }

  /// Adds version 4 reflection columns.
  static Future<void> _addReflectionColumns(Database db) async {
    for (final sql in const [
      'ALTER TABLE reflections ADD COLUMN parts_json TEXT',
      "ALTER TABLE reflections ADD COLUMN status TEXT NOT NULL DEFAULT 'accepted'",
      "ALTER TABLE reflections ADD COLUMN source TEXT NOT NULL DEFAULT 'unknown'",
      'ALTER TABLE reflections ADD COLUMN edited INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE reflections ADD COLUMN rating TEXT',
      'ALTER TABLE reflections ADD COLUMN rating_reason TEXT',
      'ALTER TABLE reflections ADD COLUMN rating_sent INTEGER NOT NULL DEFAULT 0',
    ]) {
      await db.execute(sql);
    }
  }

  /// Creates the feeling tags table.
  static Future<void> _createTagsTable(Database db) async {
    await db.execute('''
      CREATE TABLE entry_tags (
        entry_id INTEGER NOT NULL,
        tag TEXT NOT NULL,
        PRIMARY KEY (entry_id, tag),
        FOREIGN KEY (entry_id)
          REFERENCES journal_entries (id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX idx_entries_created ON journal_entries (created_at)',
    );
    await db.execute(
      'CREATE INDEX idx_reflections_entry ON reflections (entry_id)',
    );
  }

  /// Closes the open database (used when the account changes). Waits for an
  /// open that is still running, so nothing is left half open.
  static Future<void> _closeCurrent() async {
    final pending = _opening;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
    final db = _database;
    _database = null;
    _opening = null;
    if (db != null) {
      try {
        await db.close();
      } catch (_) {}
    }
  }

  /// Points the service at [userId]'s database (null: nobody signed in).
  static Future<void> switchTo(String? userId) async {
    await _closeCurrent();
    _userId = userId;
  }

  /// True when the old, shared database from before accounts is still there.
  static Future<bool> hasLegacy() async =>
      File('${await getDatabasesPath()}/$_legacyDatabaseName').exists();

  /// Gives the old shared database to [userId], once. The key is copied first,
  /// so there is never a moment when the file exists without its key.
  static Future<void> adoptLegacy(String userId) async {
    final dir = await getDatabasesPath();
    final target = '$dir/${_databaseNameFor(userId)}';
    if (await File(target).exists()) return; // this account already has its own
    final key = await _secureStorage.read(key: _legacyKeyName);
    if (key != null && key.isNotEmpty) {
      await _secureStorage.write(key: _keyNameFor(userId), value: key);
      if (await _secureStorage.read(key: _keyNameFor(userId)) != key) {
        throw StateError('The database key could not be saved.');
      }
    }
    final moved = await moveLegacyDatabase(
      Directory(dir),
      _legacyDatabaseName,
      _databaseNameFor(userId),
    );
    if (moved && key != null) await _secureStorage.delete(key: _legacyKeyName);
  }

  /// Account deletion: closes and deletes this account's local database and
  /// key. Other accounts on the phone are not touched.
  static Future<void> deleteAllLocalData() async {
    final path = '${await getDatabasesPath()}/$_databaseName';
    final db = _database;
    _database = null;

    if (db != null) {
      await db.close();
    }

    await deleteDatabase(path);
    await _secureStorage.delete(key: _databaseKeyName);
  }

  /// Gets the existing database key or creates a new random key.
  static Future<String> _getOrCreateDatabaseKey() async {
    // A failed read must never lead to a new key: that would orphan the
    // existing journal. Try a few times, then stop with the error.
    // Asked first, outside the retry loop: with nobody signed in this fails
    // at once instead of waiting.
    final keyName = _databaseKeyName;
    String? existingKey;
    for (var attempt = 0;; attempt++) {
      try {
        existingKey = await _secureStorage.read(key: keyName);
        break;
      } catch (_) {
        if (attempt >= 3) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }

    if (existingKey != null && existingKey.isNotEmpty) {
      return existingKey;
    }

    final random = Random.secure();
    final keyBytes = List<int>.generate(32, (_) => random.nextInt(256));

    final newKey = base64UrlEncode(keyBytes);

    await _secureStorage.write(key: keyName, value: newKey);

    // Use the key only if it was really saved.
    final saved = await _secureStorage.read(key: keyName);
    if (saved != newKey) {
      throw StateError('The database key could not be saved.');
    }

    return newKey;
  }

  static Future<void> _writeTags(
    DatabaseExecutor txn,
    int entryId,
    List<String> tags,
  ) async {
    await txn.delete('entry_tags', where: 'entry_id = ?', whereArgs: [entryId]);

    for (final tag in tags.toSet()) {
      await txn.insert('entry_tags', {'entry_id': entryId, 'tag': tag});
    }
  }

  /// Inserts a journal entry and its feeling tags.
  static Future<int> insertJournalEntry({
    required String content,
    required int mood,
    List<String> tags = const [],
  }) async {
    if (mood < 1 || mood > 5) {
      throw ArgumentError('mood must be 1 to 5');
    }

    final db = await database;

    return db.transaction((txn) async {
      final id = await txn.insert('journal_entries', {
        'content': content,
        'mood': mood,
        'created_at': DateTime.now().toIso8601String(),
      });

      await _writeTags(txn, id, tags);
      return id;
    });
  }

  /// Edits a journal entry and its tags.
  static Future<void> updateEntry({
    required int id,
    required String content,
    required int mood,
    List<String> tags = const [],
  }) async {
    if (mood < 1 || mood > 5) {
      throw ArgumentError('mood must be 1 to 5');
    }

    final db = await database;

    await db.transaction((txn) async {
      await txn.update(
        'journal_entries',
        {
          'content': content,
          'mood': mood,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      await _writeTags(txn, id, tags);
    });
  }

  /// Inserts a reflection linked to a journal entry.
  static Future<int> insertReflection({
    required int entryId,
    required String text,
    String? thinkingPattern,
    String? serverReflectionId,
  }) async {
    final db = await database;

    return db.insert('reflections', {
      'entry_id': entryId,
      'reflection_text': text,
      'thinking_pattern': thinkingPattern,
      'server_reflection_id': serverReflectionId,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Replaces an entry's reflection with a new reflection.
  static Future<int> replaceReflection({
    required int entryId,
    required String text,
    String? thinkingPattern,
    String? serverReflectionId,
    String? partsJson,
    String source = 'unknown',
    String status = 'draft',
  }) async {
    final db = await database;

    return db.transaction((txn) async {
      await txn.delete(
        'reflections',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      );
      // The conversation belonged to the old reflection.
      await txn.delete(
        'reflection_messages',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      );

      return txn.insert('reflections', {
        'entry_id': entryId,
        'reflection_text': text,
        'thinking_pattern': thinkingPattern,
        'server_reflection_id': serverReflectionId,
        'created_at': DateTime.now().toIso8601String(),
        'parts_json': partsJson,
        'source': source,
        'status': status,
      });
    });
  }

  /// Gets the reflection for an entry, or null.
  static Future<Map<String, dynamic>?> getReflection(int entryId) async {
    final db = await database;

    final rows = await db.query(
      'reflections',
      where: 'entry_id = ?',
      whereArgs: [entryId],
      orderBy: 'id DESC',
      limit: 1,
    );

    return rows.isEmpty ? null : rows.first;
  }

  /// Accepts a reflection draft.
  static Future<void> acceptReflection(int entryId) async {
    final db = await database;

    await db.update(
      'reflections',
      {'status': 'accepted'},
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
  }

  /// Edits the reflection text and accepts it.
  static Future<void> editReflection(int entryId, String text) async {
    final db = await database;

    await db.update(
      'reflections',
      {
        'reflection_text': text,
        'parts_json': null,
        'edited': 1,
        'status': 'accepted',
      },
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
  }

  /// Deletes a reflection draft.
  static Future<void> deleteReflection(int entryId) async {
    final db = await database;

    await db.transaction((txn) async {
      await txn.delete('reflections', where: 'entry_id = ?', whereArgs: [entryId]);
      await txn.delete('reflection_messages', where: 'entry_id = ?', whereArgs: [entryId]);
    });
  }

  /// Saves a reflection rating on the phone.
  static Future<void> setReflectionRating(
    int entryId, {
    required String rating,
    String? reason,
    bool sent = false,
  }) async {
    final db = await database;

    await db.update(
      'reflections',
      {'rating': rating, 'rating_reason': reason, 'rating_sent': sent ? 1 : 0},
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
  }

  static Future<void> markRatingSent(int entryId) async {
    final db = await database;

    await db.update(
      'reflections',
      {'rating_sent': 1},
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
  }

  static const String _entrySelect = '''
    SELECT e.id, e.content, e.mood, e.created_at, e.updated_at,
      (SELECT r.thinking_pattern FROM reflections r
         WHERE r.entry_id = e.id ORDER BY r.id DESC LIMIT 1) AS thinking_pattern,
      (SELECT r.reflection_text FROM reflections r
         WHERE r.entry_id = e.id ORDER BY r.id DESC LIMIT 1) AS reflection_text,
      (SELECT r.status FROM reflections r
         WHERE r.entry_id = e.id ORDER BY r.id DESC LIMIT 1) AS reflection_status,
      (SELECT group_concat(t.tag, ',') FROM entry_tags t
         WHERE t.entry_id = e.id) AS tags
    FROM journal_entries e
  ''';

  static String _escapeLike(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  /// Searches entries with optional keyword, date range and mood filters.
  static Future<List<Map<String, dynamic>>> searchEntries({
    String query = '',
    DateTime? from,
    DateTime? to,
    int? mood,
    int limit = 500,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];

    // Every word typed must be found (any order, any case) in the entry text,
    // in one of its feeling tags, or in the name of its thinking pattern.
    for (final word in splitSearchWords(query)) {
      final like = '%${_escapeLike(word)}%';
      final patternLike = '%${_escapeLike(word.replaceAll(RegExp(r'[\s-]+'), '_'))}%';

      where.add(
        "(e.content LIKE ? ESCAPE '\\' "
        "OR EXISTS (SELECT 1 FROM entry_tags t WHERE t.entry_id = e.id "
        "AND t.tag LIKE ? ESCAPE '\\') "
        "OR EXISTS (SELECT 1 FROM reflections r WHERE r.entry_id = e.id "
        "AND r.thinking_pattern LIKE ? ESCAPE '\\'))",
      );

      args.addAll([like, like, patternLike]);
    }

    if (from != null) {
      where.add('e.created_at >= ?');
      args.add(DateTime(from.year, from.month, from.day).toIso8601String());
    }

    if (to != null) {
      where.add('e.created_at < ?');
      args.add(
        DateTime(
          to.year,
          to.month,
          to.day,
        ).add(const Duration(days: 1)).toIso8601String(),
      );
    }

    if (mood != null) {
      where.add('e.mood = ?');
      args.add(mood);
    }

    final sql =
        '$_entrySelect'
        '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'}'
        ' ORDER BY e.created_at DESC LIMIT ?';

    args.add(limit);
    return db.rawQuery(sql, args);
  }

  /// Mood, thinking pattern and feeling tags of every entry, oldest first, for Insights.
  /// Only small fields are read, not the journal entry text.
  static Future<List<Map<String, Object?>>> getInsightRows() async {
    final db = await database;

    return db.rawQuery('''
      SELECT e.created_at, e.mood,
        (SELECT r.thinking_pattern FROM reflections r
           WHERE r.entry_id = e.id ORDER BY r.id DESC LIMIT 1) AS thinking_pattern,
        (SELECT group_concat(t.tag, ',') FROM entry_tags t
           WHERE t.entry_id = e.id) AS tags
      FROM journal_entries e
      ORDER BY e.created_at ASC
    ''');
  }

  /// Gets one entry with its mood, tags and saved reflection (FR-16).
  static Future<Map<String, dynamic>?> getEntry(int id) async {
    final db = await database;

    final rows = await db.rawQuery('$_entrySelect WHERE e.id = ?', [id]);

    return rows.isEmpty ? null : rows.first;
  }

  /// Gets recent journal entries with their associated reflections.
  static Future<List<Map<String, dynamic>>> getRecentEntries({int limit = 5}) =>
      searchEntries(limit: limit);

  /// Reads all journal entries from the encrypted database.
  static Future<List<Map<String, dynamic>>> getJournalEntries() async {
    final db = await database;

    return db.query('journal_entries', orderBy: 'created_at DESC');
  }

  /// Deletes a journal entry and everything attached to it.
  static Future<void> deleteJournalEntry(int id) async {
    final db = await database;

    await db.transaction((txn) async {
      await txn.delete('reflections', where: 'entry_id = ?', whereArgs: [id]);

      await txn.delete('reflection_messages', where: 'entry_id = ?', whereArgs: [id]);

      await txn.delete('entry_tags', where: 'entry_id = ?', whereArgs: [id]);

      await txn.delete('journal_entries', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Deletes several journal entries and everything attached to them in one
  /// transaction (batch delete in History).
  static Future<void> deleteJournalEntries(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    final marks = List.filled(ids.length, '?').join(',');

    await db.transaction((txn) async {
      await txn.delete('reflections', where: 'entry_id IN ($marks)', whereArgs: ids);
      await txn.delete('reflection_messages', where: 'entry_id IN ($marks)', whereArgs: ids);
      await txn.delete('entry_tags', where: 'entry_id IN ($marks)', whereArgs: ids);
      await txn.delete('journal_entries', where: 'id IN ($marks)', whereArgs: ids);
    });
  }
}
