import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/features/backup/models/backup_format.dart';

void main() {
  final now = DateTime(2026, 12, 6, 15, 30);

  group('formatBackupTime', () {
    test('under a minute', () => expect(formatBackupTime(now.subtract(const Duration(seconds: 20)), now), 'Just now'));
    test('a time in the future is treated as just now',
        () => expect(formatBackupTime(now.add(const Duration(minutes: 5)), now), 'Just now'));
    test('one minute', () => expect(formatBackupTime(now.subtract(const Duration(minutes: 1)), now), '1 minute ago'));
    test('minutes', () => expect(formatBackupTime(now.subtract(const Duration(minutes: 42)), now), '42 minutes ago'));
    test('earlier today', () => expect(formatBackupTime(DateTime(2026, 12, 6, 9, 5), now), 'Today at 9:05 am'));
    test('afternoon', () => expect(formatBackupTime(DateTime(2026, 12, 6, 13, 0), DateTime(2026, 12, 6, 20)), 'Today at 1:00 pm'));
    test('noon and midnight', () {
      expect(formatBackupTime(DateTime(2026, 12, 6, 12, 0), DateTime(2026, 12, 6, 20)), 'Today at 12:00 pm');
      expect(formatBackupTime(DateTime(2026, 12, 6, 0, 10), DateTime(2026, 12, 6, 20)), 'Today at 12:10 am');
    });
    test('yesterday', () => expect(formatBackupTime(DateTime(2026, 12, 5, 21, 45), now), 'Yesterday at 9:45 pm'));
    test('older dates', () => expect(formatBackupTime(DateTime(2026, 11, 20, 8), now), '20 Nov 2026'));
  });

  group('formatBackupSize', () {
    test('bytes', () => expect(formatBackupSize(820), '820 B'));
    test('kilobytes', () => expect(formatBackupSize(14 * 1024), '14 KB'));
    test('megabytes', () => expect(formatBackupSize(1363149), '1.3 MB'));
    test('zero', () => expect(formatBackupSize(0), '0 B'));
  });

  test('countWord uses the right form', () {
    expect(countWord(1, 'journal entry', 'journal entries'), '1 journal entry');
    expect(countWord(0, 'exercise', 'exercises'), '0 exercises');
    expect(countWord(12, 'exercise', 'exercises'), '12 exercises');
  });
}
