import 'dart:typed_data';

import '../../auth/services/auth_service.dart';
import '../models/backup_errors.dart';

/// What the server knows about this account's backup. No contents.
class RemoteBackupInfo {
  const RemoteBackupInfo({
    required this.exists,
    this.revision = 0,
    this.schemaVersion = 0,
    this.sizeBytes = 0,
    this.updatedAt,
  });

  final bool exists;
  final int revision;
  final int schemaVersion;
  final int sizeBytes;
  final DateTime? updatedAt;

  static const none = RemoteBackupInfo(exists: false);

  factory RemoteBackupInfo.fromJson(Map<String, dynamic> d) {
    if (d['exists'] != true) return none;
    return RemoteBackupInfo(
      exists: true,
      revision: (d['revision'] as num?)?.toInt() ?? 0,
      schemaVersion: (d['schemaVersion'] as num?)?.toInt() ?? 0,
      sizeBytes: (d['sizeBytes'] as num?)?.toInt() ?? 0,
      updatedAt: DateTime.tryParse('${d['updatedAt']}')?.toLocal(),
    );
  }
}

class RemoteBackupFile {
  const RemoteBackupFile({required this.revision, required this.bytes});
  final int revision;
  final Uint8List bytes;
}

class UploadedBackup {
  const UploadedBackup({required this.revision, required this.updatedAt});
  final int revision;
  final DateTime updatedAt;
}

/// The server side of backup (Part 13a). Tests use a fake.
abstract class BackupApi {
  Future<RemoteBackupInfo> info();

  /// The encrypted file, or null when the account has no backup.
  Future<RemoteBackupFile?> download();

  /// Saves a new version. [expectedRevision] is the revision this phone last
  /// saw (0 for a first backup). Throws [BackupConflictException] when another
  /// phone saved a newer one.
  Future<UploadedBackup> upload(
    Uint8List bytes, {
    required int expectedRevision,
    required int schemaVersion,
  });

  Future<void> delete();
}

class HttpBackupApi implements BackupApi {
  HttpBackupApi([AuthService? auth]) : _auth = auth ?? AuthService.instance;
  final AuthService _auth;

  @override
  Future<RemoteBackupInfo> info() async {
    final r = await _auth.authorizedGet('/backup/info');
    if (r.statusCode != 200) throw _fail(r.statusCode, r.body);
    return RemoteBackupInfo.fromJson(decodeJson(r.body));
  }

  @override
  Future<RemoteBackupFile?> download() async {
    final r = await _auth.authorizedBytes('GET', '/backup');
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw _fail(r.statusCode, r.body);
    final revision = int.tryParse(r.headers['x-backup-revision'] ?? '') ?? 0;
    return RemoteBackupFile(revision: revision, bytes: r.bodyBytes);
  }

  @override
  Future<UploadedBackup> upload(
    Uint8List bytes, {
    required int expectedRevision,
    required int schemaVersion,
  }) async {
    final r = await _auth.authorizedBytes(
      'PUT',
      '/backup',
      bytes: bytes,
      headers: {
        'Content-Type': 'application/octet-stream',
        'X-Backup-Expected-Revision': '$expectedRevision',
        'X-Backup-Schema-Version': '$schemaVersion',
      },
    );
    if (r.statusCode != 200) throw _fail(r.statusCode, r.body);
    final d = decodeJson(r.body);
    return UploadedBackup(
      revision: (d['revision'] as num?)?.toInt() ?? expectedRevision + 1,
      updatedAt: DateTime.tryParse('${d['updatedAt']}')?.toLocal() ?? DateTime.now(),
    );
  }

  @override
  Future<void> delete() async {
    final r = await _auth.authorizedDelete('/backup');
    if (r.statusCode != 204 && r.statusCode != 200) throw _fail(r.statusCode, r.body);
  }

  static BackupException _fail(int status, String body) {
    final d = decodeJson(body);
    final code = d['code'] as String?;
    if (status == 409 && code == 'backup_conflict') {
      return BackupConflictException((d['currentRevision'] as num?)?.toInt() ?? 0);
    }
    if (status == 413 || code == 'backup_too_large') {
      return BackupServerException(
        'Your backup is too large to upload.',
        status: status,
        code: code,
      );
    }
    return BackupServerException(problemMessage(d, status), status: status, code: code);
  }
}
