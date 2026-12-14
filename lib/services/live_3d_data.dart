// What the 3D Live page needs, as JSON-ready maps. Pure
// Dart, so a script on a computer can write the same data for a preview.

import '../data/line6_track.dart';
import '../data/stations.dart';
import 'timetable.dart';

/// The line, its stations, your station and the clock.
Map<String, Object?> live3dInit({
  required int station,
  required bool follow,
  required DateTime now,
  required bool closed,
  required bool reducedMotion,
  bool debug = false,
}) =>
    {
      'track': [
        for (final p in line6Track) [p.$1, p.$2],
      ],
      'stations': [
        for (var i = 0; i < stationCoords.length; i++)
          {'name': openStations[i].name, 'lat': stationCoords[i].$1, 'lon': stationCoords[i].$2},
      ],
      'mine': station,
      'follow': follow,
      'reducedMotion': reducedMotion,
      'debug': debug,
      ...live3dClock(now, closed: closed),
    };

/// Today's timetable and the minute of the day, to keep the trains on time.
Map<String, Object?> live3dClock(DateTime now, {required bool closed}) {
  final tt = Timetable.forDay(now);
  return {
    'minute': minuteOfDay(now),
    'timetable': {
      'south': tt.departures(south: true),
      'north': tt.departures(south: false),
      'run': Timetable.runMinutes,
      'dwell': Timetable.dwellMinutes,
      'segments': lineSegments,
      // Minutes from Uttara North's departure to each station, going south.
      'stops': [for (var i = 0; i <= lineSegments; i++) arrivalAfter(i, south: true)],
    },
    'closed': closed,
  };
}
