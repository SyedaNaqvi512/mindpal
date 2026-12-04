import 'dart:io';

/// Moves the database file [legacyName] in [dir], with its journal files, to
/// [newName]. Never overwrites an existing file. Returns true when it moved.
Future<bool> moveLegacyDatabase(Directory dir, String legacyName, String newName) async {
  final from = File('${dir.path}/$legacyName');
  final to = File('${dir.path}/$newName');
  if (!await from.exists() || await to.exists()) return false;
  await from.rename(to.path);
  for (final suffix in const ['-journal', '-wal', '-shm']) {
    final extra = File('${from.path}$suffix');
    if (await extra.exists()) {
      try {
        await extra.rename('${to.path}$suffix');
      } catch (_) {}
    }
  }
  return true;
}
