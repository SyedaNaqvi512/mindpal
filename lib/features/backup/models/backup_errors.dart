/// Problems with an encrypted backup. Each one has a message the person can read.
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The file is not a MindPal backup, is cut short, or was changed.
class BackupFormatException extends BackupException {
  const BackupFormatException([
    super.message = 'This backup file is damaged and can not be opened.',
  ]);
}

/// The backup was made by a newer version of the app.
class BackupUnsupportedException extends BackupException {
  const BackupUnsupportedException([
    super.message = 'This backup was made by a newer version of MindPal. Update the app and try again.',
  ]);
}

/// The passphrase or the recovery key does not open this backup.
class BackupWrongKeyException extends BackupException {
  const BackupWrongKeyException([
    super.message = 'That passphrase or recovery key does not open this backup.',
  ]);
}

/// The backup belongs to another MindPal account.
class BackupWrongAccountException extends BackupException {
  const BackupWrongAccountException([
    super.message = 'This backup belongs to a different account.',
  ]);
}
