// Short, readable text for dates and sizes on the Backup screens.

const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${_two(t.minute)} ${t.hour < 12 ? 'am' : 'pm'}';
}

/// "Just now", "12 minutes ago", "Today at 3:05 pm", "Yesterday at 9:10 am",
/// or "6 Dec 2026".
String formatBackupTime(DateTime time, DateTime now) {
  final diff = now.difference(time);
  if (diff.isNegative || diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) {
    final m = diff.inMinutes;
    return '$m ${m == 1 ? 'minute' : 'minutes'} ago';
  }
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  final days = today.difference(day).inDays;
  if (days == 0) return 'Today at ${_clock(time)}';
  if (days == 1) return 'Yesterday at ${_clock(time)}';
  return '${time.day} ${_months[time.month - 1]} ${time.year}';
}

/// "820 B", "14 KB", "1.3 MB".
String formatBackupSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String countWord(int n, String one, String many) => '$n ${n == 1 ? one : many}';
