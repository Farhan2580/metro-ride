// One metro service alert: the metro closed, stations closed, changed hours, a
// delay, a note, or "running again". They arrive as Firebase pushes
// (see docs/service-alerts-how-to.md); the Friday one is built in. All times
// are Dhaka time (UTC+6, no daylight saving), whatever the phone is set to,
// and are kept as UTC instants. Pure Dart, no Flutter.

import '../data/stations.dart';
import 'timetable.dart';

enum AlertKind { closed, stations, hours, delay, info, normal }

const _dhaka = Duration(hours: 6);

/// Dhaka's wall clock at [t], as a UTC DateTime whose fields read in Dhaka.
DateTime dhakaWall(DateTime t) => t.toUtc().add(_dhaka);

/// The instant at a Dhaka wall-clock time (out-of-range days roll over).
DateTime _at(int y, int m, int d, [int h = 0, int min = 0, int s = 0]) =>
    DateTime.utc(y, m, d, h, min, s).subtract(_dhaka);

DateTime endOfDhakaDay(DateTime t) {
  final w = dhakaWall(t);
  return _at(w.year, w.month, w.day, 23, 59, 59);
}

final _dateTime = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{2}))?$');

/// Reads "2027-03-10" or "2027-03-10 06:40" as Dhaka time. A date alone is
/// the start of that day, or with [endOfDay] its last second. Null if it
/// isn't a real date or time.
DateTime? parseDhaka(String s, {bool endOfDay = false}) {
  final m = _dateTime.firstMatch(s.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final check = DateTime.utc(y, mo, d);
  if (check.year != y || check.month != mo || check.day != d) return null;
  if (m[4] == null) return endOfDay ? _at(y, mo, d, 23, 59, 59) : _at(y, mo, d);
  final h = int.parse(m[4]!), min = int.parse(m[5]!);
  if (h > 23 || min > 59) return null;
  return _at(y, mo, d, h, min);
}

String _squash(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');

class ServiceAlert {
  final String id;
  final AlertKind kind;
  final String title;
  final String body;
  final DateTime from; // UTC
  final DateTime until; // UTC, inclusive
  final List<int> stations; // indexes into openStations
  final List<String> stationNames; // as typed in the notice
  final String? back; // "Thursday 6:40 am"
  final bool builtIn;

  const ServiceAlert({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    required this.from,
    required this.until,
    this.stations = const [],
    this.stationNames = const [],
    this.back,
    this.builtIn = false,
  });

  /// From a push: its title and text, plus optional data fields (kind, from,
  /// until, stations, back). A bad or missing field takes its default; an
  /// alert is never dropped for one.
  factory ServiceAlert.fromPush({
    required String id,
    required String title,
    String body = '',
    Map<String, String> data = const {},
    required DateTime sentAt,
  }) {
    final raw = (data['kind'] ?? '').trim().toLowerCase();
    final kind = AlertKind.values.firstWhere((k) => k.name == raw, orElse: () => AlertKind.info);
    final from = parseDhaka(data['from'] ?? '') ?? sentAt.toUtc();
    var until = parseDhaka(data['until'] ?? '', endOfDay: true) ?? endOfDhakaDay(from);
    if (until.isBefore(from)) until = endOfDhakaDay(from);
    final names = (data['stations'] ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final open = openStations.map((s) => _squash(s.name)).toList();
    final back = data['back']?.trim();
    return ServiceAlert(
      id: id,
      kind: kind,
      title: title.trim(),
      body: body.trim(),
      from: from,
      until: until,
      stations: [
        for (final n in names)
          if (open.contains(_squash(n))) open.indexOf(_squash(n)),
      ],
      stationNames: names,
      back: back == null || back.isEmpty ? null : back,
    );
  }

  factory ServiceAlert.fromJson(Map<String, dynamic> j) => ServiceAlert(
        id: j['id'] as String,
        kind: AlertKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => AlertKind.info),
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        from: DateTime.fromMillisecondsSinceEpoch(j['from'] as int, isUtc: true),
        until: DateTime.fromMillisecondsSinceEpoch(j['until'] as int, isUtc: true),
        stations: [for (final s in j['stations'] as List? ?? const []) s as int],
        stationNames: [for (final s in j['stationNames'] as List? ?? const []) s as String],
        back: j['back'] as String?,
        builtIn: j['builtIn'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'body': body,
        'from': from.millisecondsSinceEpoch,
        'until': until.millisecondsSinceEpoch,
        'stations': stations,
        'stationNames': stationNames,
        'back': back,
        'builtIn': builtIn,
      };

  ServiceAlert endingAt(DateTime t) => ServiceAlert(
        id: id,
        kind: kind,
        title: title,
        body: body,
        from: from,
        until: t.isBefore(from) ? from : t,
        stations: stations,
        stationNames: stationNames,
        back: back,
        builtIn: builtIn,
      );

  bool coversAt(DateTime t) => !t.isBefore(from) && !t.isAfter(until);

  /// Only a closure means no trains at all.
  bool get stopsTrains => kind == AlertKind.closed;
}

String clockText(int minutes, {bool short = false}) {
  final h = minutes ~/ 60, m = minutes % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  final half = h < 12 ? 'am' : 'pm';
  return short && m == 0 ? '$h12 $half' : '$h12:${m.toString().padLeft(2, '0')} $half';
}

String _time(DateTime wall) => clockText(wall.hour * 60 + wall.minute);

/// On a Friday before the first train: the metro runs only from the afternoon.
ServiceAlert? fridayAlert(DateTime now) {
  final w = dhakaWall(now);
  if (w.weekday != DateTime.friday) return null;
  final first = Timetable.forDay(w).firstSouth.round();
  final until = _at(w.year, w.month, w.day).add(Duration(minutes: first));
  if (!now.isBefore(until)) return null;
  final day = '${w.year}-${w.month.toString().padLeft(2, '0')}-${w.day.toString().padLeft(2, '0')}';
  return ServiceAlert(
    id: 'friday-$day',
    kind: AlertKind.hours,
    title: 'No trains until about ${clockText(first, short: true)} (Friday)',
    body: 'On Fridays the metro runs from the afternoon until night.',
    from: _at(w.year, w.month, w.day),
    until: until,
    builtIn: true,
  );
}

/// When to remind about [a] on the phone: 9 pm the night before it starts
/// and 6 am on its first day, keeping only times after [now] while the
/// alert is still on.
List<(DateTime, String)> reminders(ServiceAlert a, DateTime now) {
  final w = dhakaWall(a.from);
  return [
    (_at(w.year, w.month, w.day - 1, 21), 'Tomorrow: ${a.title}'),
    (_at(w.year, w.month, w.day, 6), 'Today: ${a.title}'),
  ].where((r) => r.$1.isAfter(now) && r.$1.isBefore(a.until)).toList();
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// When [a] is on, in words: "Today, all day", "Today until 3:00 pm",
/// "Thu 18 Mar 6:40 am – 2:00 pm", "Thu 18 Mar – Sat 20 Mar".
String whenText(ServiceAlert a, DateTime now) {
  final f = dhakaWall(a.from), u = dhakaWall(a.until), n = dhakaWall(now);
  String day(DateTime w) {
    final days = DateTime.utc(w.year, w.month, w.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    if (days == -1) return 'Yesterday';
    return '${_weekdays[w.weekday - 1]} ${w.day} ${_months[w.month - 1]}';
  }

  final startsAtMidnight = f.hour == 0 && f.minute == 0;
  final endsAtNight = u.hour == 23 && u.minute == 59;
  final oneDay = f.year == u.year && f.month == u.month && f.day == u.day;
  if (oneDay) {
    if (startsAtMidnight && endsAtNight) return '${day(f)}, all day';
    if (endsAtNight) return '${day(f)} from ${_time(f)}';
    if (startsAtMidnight || !a.from.isAfter(now)) return '${day(f)} until ${_time(u)}';
    return '${day(f)} ${_time(f)} – ${_time(u)}';
  }
  final start = startsAtMidnight ? day(f) : '${day(f)} ${_time(f)}';
  final end = endsAtNight ? day(u) : '${day(u)} ${_time(u)}';
  return '$start – $end';
}
