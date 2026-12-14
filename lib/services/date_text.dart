// How dates, hours and card numbers read in the app. Pure Dart, no Flutter.

const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _weekdayLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthLong = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "2 PM", "12 AM". The card stores hours only.
String hourLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "27 Sep", or "27 Sep 2026" outside the current year or when [alwaysYear].
String shortDate(DateTime d, {DateTime? now, bool alwaysYear = false}) {
  final year = alwaysYear || d.year != (now ?? DateTime.now()).year ? ' ${d.year}' : '';
  return '${d.day} ${_monthShort[d.month - 1]}$year';
}

/// "Sunday, 27 September 2026"
String longDate(DateTime d) => '${_weekdayLong[d.weekday - 1]}, ${d.day} ${_monthLong[d.month - 1]} ${d.year}';

/// "Today", "Yesterday", "Sun, 27 Sep", or "Date not on card".
String dayLabel(DateTime? d, {DateTime? now}) {
  if (d == null) return 'Date not on card';
  final n = now ?? DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return '${_weekdayShort[d.weekday - 1]}, ${shortDate(d, now: n)}';
}

/// "012E5510F3CD432A" -> "012E 5510 F3CD 432A"
String groupedCardId(String id) => [
      for (var i = 0; i < id.length; i += 4) id.substring(i, i + 4 > id.length ? id.length : i + 4),
    ].join(' ');
