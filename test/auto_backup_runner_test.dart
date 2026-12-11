import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/services/backup_auto.dart';

void main() {
  test('the runner does nothing when nobody is signed in', () async {
    // No account is open, so it must return quietly and never throw.
    await AutoBackupRunner.run();
  });
}
