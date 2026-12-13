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
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Messenger-style stamp: time today, weekday this week, then "13 Apr",
/// with the year added for older years.
String shortTime(DateTime? t, DateTime now) {
  if (t == null) return '';
  final l = t.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(l.year, l.month, l.day);
  final diff = today.difference(day).inDays;
  if (diff <= 0) {
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
  if (diff < 7) return _weekdays[l.weekday - 1];
  final base = '${l.day} ${_months[l.month - 1]}';
  return l.year == now.year ? base : '$base ${l.year}';
}

/// Section heading for a chat last touched at [t].
String dayLabel(DateTime? t, DateTime now) {
  if (t == null) return 'Older';
  final l = t.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(DateTime(l.year, l.month, l.day)).inDays;
  return switch (diff) {
    <= 0 => 'Today',
    1 => 'Yesterday',
    <= 7 => 'Previous 7 days',
    <= 30 => 'Previous 30 days',
    _ => 'Older',
  };
}
