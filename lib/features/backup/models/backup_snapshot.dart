import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'backup_errors.dart';

/// Everything that goes into a backup, as plain data: the account's journal
/// tables and a few of its settings. Insights are not stored; they are worked
/// out again from the entries.
///
/// A file can come from outside the phone, so [fromJson] checks every table, column
/// and link before anything is written to the database.
class BackupSnapshot {
  BackupSnapshot({
    required this.createdAt,
    required Map<String, List<Map<String, Object?>>> tables,
    Map<String, String> prefs = const {},
  })  : tables = Map.unmodifiable(tables),
        prefs = Map.unmodifiable(prefs);

  /// Version of this data layout (not of the file format).
  static const int schema = 1;

  final DateTime createdAt;
  final Map<String, List<Map<String, Object?>>> tables;
  final Map<String, String> prefs;

  /// Parents first, then the tables that point to them. Used to write rows back.
  static const List<String> insertOrder = [
    'journal_entries',
    'reflections',
    'entry_tags',
    'exercise_sessions',
    'reflection_messages',
  ];

  /// The opposite order, used to clear the tables before a restore.
  static List<String> get deleteOrder => insertOrder.reversed.toList();

  static const Map<String, List<String>> _columns = {
    'journal_entries': ['id', 'content', 'mood', 'created_at', 'updated_at'],
    'reflections': [
      'id', 'entry_id', 'reflection_text', 'thinking_pattern', 'server_reflection_id',
      'created_at', 'parts_json', 'status', 'source', 'edited', 'rating',
      'rating_reason', 'rating_sent',
    ],
    'entry_tags': ['entry_id', 'tag'],
    'exercise_sessions': [
      'id', 'exercise_id', 'status', 'entry_id', 'data_json', 'balanced_thought',
      'created_at', 'updated_at', 'completed_at',
    ],
    'reflection_messages': [
      'id', 'entry_id', 'role', 'content', 'suggestions_json', 'created_at',
    ],
  };

  static const Map<String, List<String>> _required = {
    'journal_entries': ['id', 'content', 'mood', 'created_at'],
    'reflections': ['id', 'entry_id', 'reflection_text', 'created_at'],
    'entry_tags': ['entry_id', 'tag'],
    'exercise_sessions': ['id', 'exercise_id', 'status', 'data_json', 'created_at', 'updated_at'],
    'reflection_messages': ['id', 'entry_id', 'role', 'content', 'created_at'],
  };

  static const int _maxPrefs = 50;

  List<Map<String, Object?>> rows(String table) => tables[table] ?? const [];

  int get entryCount => rows('journal_entries').length;
  int get exerciseCount => rows('exercise_sessions').length;
  bool get isEmpty => insertOrder.every((t) => rows(t).isEmpty);

  Map<String, Object?> toJson() => {
        'schema': schema,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'tables': {for (final t in insertOrder) t: rows(t)},
        'prefs': prefs,
      };

  /// JSON, then gzip. This is what gets encrypted.
  Uint8List toBytes() =>
      Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(toJson()))));

  static BackupSnapshot fromBytes(Uint8List bytes) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(gzip.decode(bytes)));
    } on Object {
      throw const BackupFormatException();
    }
    return fromJson(decoded);
  }

  static BackupSnapshot fromJson(Object? json) {
    if (json is! Map) throw const BackupFormatException();

    final version = json['schema'];
    if (version is! int || version < 1) throw const BackupFormatException();
    if (version > schema) throw const BackupUnsupportedException();

    final created = DateTime.tryParse('${json['createdAt']}');
    if (created == null) throw const BackupFormatException();

    final rawTables = json['tables'];
    if (rawTables is! Map) throw const BackupFormatException();

    final tables = <String, List<Map<String, Object?>>>{};
    for (final table in insertOrder) {
      tables[table] = _cleanRows(table, rawTables[table]);
    }

    _checkLinks(tables);

    return BackupSnapshot(
      createdAt: created,
      tables: tables,
      prefs: _cleanPrefs(json['prefs']),
    );
  }

  // Keeps only the columns this version knows, so a file can not put anything
  // else into the database. Unknown tables are ignored.
  static List<Map<String, Object?>> _cleanRows(String table, Object? raw) {
    if (raw == null) return const [];
    if (raw is! List) throw const BackupFormatException();

    final allowed = _columns[table]!;
    final must = _required[table]!;
    final out = <Map<String, Object?>>[];

    for (final item in raw) {
      if (item is! Map) throw const BackupFormatException();
      final row = <String, Object?>{};
      for (final column in allowed) {
        if (!item.containsKey(column)) continue;
        final v = item[column];
        if (v != null && v is! String && v is! int) {
          throw const BackupFormatException();
        }
        row[column] = v;
      }
      for (final column in must) {
        if (row[column] == null) throw const BackupFormatException();
      }
      out.add(row);
    }
    return out;
  }

  // Every row that points to an entry must point to one that is in the file,
  // and ids must not repeat. Otherwise the database would refuse the restore
  // half way.
  static void _checkLinks(Map<String, List<Map<String, Object?>>> tables) {
    final entryIds = <Object?>{};
    for (final row in tables['journal_entries']!) {
      if (!entryIds.add(row['id'])) throw const BackupFormatException();
    }

    for (final table in ['reflections', 'exercise_sessions', 'reflection_messages']) {
      final ids = <Object?>{};
      for (final row in tables[table]!) {
        if (!ids.add(row['id'])) throw const BackupFormatException();
        final entryId = row['entry_id'];
        if (entryId != null && !entryIds.contains(entryId)) {
          throw const BackupFormatException();
        }
      }
    }

    final tagKeys = <String>{};
    for (final row in tables['entry_tags']!) {
      if (!entryIds.contains(row['entry_id'])) throw const BackupFormatException();
      if (!tagKeys.add('${row['entry_id']}|${row['tag']}')) {
        throw const BackupFormatException();
      }
    }
  }

  static Map<String, String> _cleanPrefs(Object? raw) {
    if (raw == null) return const {};
    if (raw is! Map) throw const BackupFormatException();
    final out = <String, String>{};
    for (final e in raw.entries) {
      final k = e.key;
      final v = e.value;
      if (k is! String || v is! String) throw const BackupFormatException();
      if (k.isEmpty || k.length > 64 || v.length > 256) continue;
      out[k] = v;
      if (out.length >= _maxPrefs) break;
    }
    return out;
  }
}
