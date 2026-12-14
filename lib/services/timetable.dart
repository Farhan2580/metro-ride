// Where trains probably are on Line 6, worked out from the timetable: Dhaka
// metro publishes no live train positions. The first and last trains and the
// 38 minutes end to end are what the published schedule pages agree on
// (dhakametrorail.org, dhakametro.info citing The Daily Star, bdtraineticket.com,
// December 2026); they are not DMTCL's own. The time between two stations
// follows the distance between them along the track. Pure Dart, no Flutter.

import 'dart:math' as math;

import '../data/stations.dart';

/// All times are minutes after midnight.
class Timetable {
  final double firstSouth; // from Uttara North toward Motijheel
  final double firstNorth; // from Motijheel toward Uttara North
  final double lastSouth;
  final double lastNorth;
  const Timetable(this.firstSouth, this.firstNorth, this.lastSouth, this.lastNorth);

  /// Terminal to terminal, stops included.
  static const runMinutes = 38.0;

  /// How long a train waits at each station.
  static const dwellMinutes = 0.5;

  /// Every 6 minutes 7-11 and 16-20, otherwise every 10 (an estimate).
  static double headwayAt(double minuteOfDay) {
    final h = minuteOfDay / 60;
    return (h >= 7 && h < 11) || (h >= 16 && h < 20) ? 6 : 10;
  }

  /// Saturday to Thursday all day; Friday from the afternoon.
  static Timetable forDay(DateTime d) => d.weekday == DateTime.friday
      ? const Timetable(15 * 60, 15 * 60 + 20, 21 * 60 + 50, 22 * 60 + 30)
      : const Timetable(6 * 60 + 30, 7 * 60 + 15, 21 * 60 + 50, 22 * 60 + 30);

  /// When trains leave their first station, in one direction.
  List<double> departures({required bool south}) {
    final out = <double>[];
    var t = south ? firstSouth : firstNorth;
    final last = south ? lastSouth : lastNorth;
    while (t <= last) {
      out.add(t);
      t += headwayAt(t);
    }
    return out;
  }
}

double minuteOfDay(DateTime t) => t.hour * 60 + t.minute + t.second / 60 + t.millisecond / 60000;

/// Gaps between the open stations (15 on Line 6).
final int lineSegments = openStations.length - 1;

/// Metres along the track from Uttara North to each open station (the
/// track's own figures, RailTrack.at; a test keeps them in step).
const stationMetres = <double>[
  0, 1085, 2626, 4832, 5624, 6849, 7928, 8911, 10375, 11744, 12907, 14056, 15351, 16320, 17644, 18886, //
];

/// Minutes from Uttara North's departure to reaching each station, going
/// south. Every stretch starts with the stop at its first station; the run
/// after it is the time to speed up to 80 km/h at 0.9 m/s², go on and brake
/// over that stretch, with all the runs stretched alike so the whole line
/// takes [Timetable.runMinutes].
final List<double> _arrivals = () {
  const top = 22.0, accel = 0.9; // m/s, m/s²
  double runSeconds(double m) => m >= top * top / accel ? m / top + top / accel : 2 * math.sqrt(m / accel);
  final runs = [for (var i = 0; i < lineSegments; i++) runSeconds(stationMetres[i + 1] - stationMetres[i])];
  final total = runs.fold(0.0, (a, b) => a + b);
  final scale = (Timetable.runMinutes - lineSegments * Timetable.dwellMinutes) / (total / 60);
  final out = <double>[0];
  for (final r in runs) {
    out.add(out.last + Timetable.dwellMinutes + r / 60 * scale);
  }
  out[lineSegments] = Timetable.runMinutes; // exactly, whatever the rounding
  return out;
}();

/// Minutes after a train leaves its first station that it reaches [station]
/// going [south] (or north). The stretches take the same time either way.
double arrivalAfter(int station, {required bool south}) =>
    south ? _arrivals[station] : Timetable.runMinutes - _arrivals[station];

/// Where a train that left its first station at [departed] is at [now],
/// counted in stations from Uttara North (0) to Motijheel; null if it isn't
/// on the line.
double? trainAt(double departed, double now, {required bool south}) {
  final elapsed = now - departed;
  if (elapsed < 0 || elapsed > Timetable.runMinutes) return null;
  // Stations reached so far, counted from the train's own first station.
  double reach(int hops) => arrivalAfter(south ? hops : lineSegments - hops, south: south);
  var k = 0;
  while (k < lineSegments && reach(k + 1) <= elapsed) {
    k++;
  }
  var p = k.toDouble();
  if (k < lineSegments) {
    final within = elapsed - reach(k), stretch = reach(k + 1) - reach(k);
    if (within > Timetable.dwellMinutes) {
      p += ((within - Timetable.dwellMinutes) / (stretch - Timetable.dwellMinutes)).clamp(0.0, 1.0);
    }
  }
  return south ? p : lineSegments - p;
}

/// Minutes until the next train reaches [station] going [south]; null when no
/// more trains run today.
double? nextAt(Timetable tt, int station, double now, {required bool south}) {
  for (final d in tt.departures(south: south)) {
    final arrive = d + arrivalAfter(station, south: south);
    if (arrive >= now - 0.1) return (arrive - now).clamp(0, double.infinity).toDouble();
  }
  return null;
}
