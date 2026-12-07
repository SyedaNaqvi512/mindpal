import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/backup_snapshot.dart';

/// A short code for the journal data in a snapshot (not its settings). Two
/// snapshots with the same data have the same code, and any change to an entry,
/// a reflection, an exercise or a chat message, or any deletion, changes it. The
/// phone keeps the code of the last backup and compares, to know whether there is
/// anything new to save. The code is a one-way hash and leaves the phone nowhere.
String backupFingerprint(BackupSnapshot snapshot) {
  final data = jsonEncode([
    for (final table in BackupSnapshot.insertOrder)
      [table, [for (final row in snapshot.rows(table)) _canonical(row)]],
  ]);
  return sha256.convert(utf8.encode(data)).toString();
}

// The same row can arrive with its columns in another order, or with empty values
// left out (a row read from the database against a row read from a backup file).
// Sorting the columns and dropping empty values makes both give the same code.
Map<String, Object?> _canonical(Map<String, Object?> row) {
  final keys = row.keys.where((k) => row[k] != null).toList()..sort();
  return {for (final k in keys) k: row[k]};
}
