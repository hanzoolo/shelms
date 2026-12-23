// Number and unit are joined with a no-break space (\u00A0), so a line
// never wraps between them ("3" at the end of one line, "KB" on the next).

/// "1 page", "12 pages".
String formatPages(int n) => n == 1 ? '1\u00A0page' : '$n\u00A0pages';

/// "850 KB", "1.2 MB". Uses 1024, like Android's file manager.
String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes\u00A0B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.round()}\u00A0KB';
  final mb = kb / 1024;
  return mb < 10 ? '${mb.toStringAsFixed(1)}\u00A0MB' : '${mb.round()}\u00A0MB';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "18 Nov 2026, 14:05" in the phone's local time. Written by hand to avoid
/// adding the `intl` package for one format.
String formatDateTime(DateTime t) {
  final local = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.day} ${_months[local.month - 1]} ${local.year}, '
      '${two(local.hour)}:${two(local.minute)}';
}
