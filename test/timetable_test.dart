import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/ride.dart';
import 'package:metro_sathi/services/timetable.dart';
import 'package:metro_sathi/services/live_3d_data.dart';

void main() {
  final sunday = DateTime(2026, 12, 13);
  final friday = DateTime(2026, 12, 11);

  test('first trains: 6:30 from Uttara North, 7:15 from Motijheel; Friday from the afternoon', () {
    expect(Timetable.forDay(sunday).firstSouth, 6 * 60 + 30);
    expect(Timetable.forDay(sunday).firstNorth, 7 * 60 + 15);
    expect(Timetable.forDay(friday).firstSouth, 15 * 60);
  });

  test('terminal to terminal takes 38 minutes, either way', () {
    expect(Timetable.runMinutes, 38);
    expect(arrivalAfter(lineSegments, south: true), closeTo(38, 1e-9));
    expect(arrivalAfter(0, south: false), closeTo(38, 1e-9));
    expect(arrivalAfter(0, south: true), 0);
    expect(arrivalAfter(lineSegments, south: false), 0);
  });

  test('the station distances the timetable uses are the track\'s own', () {
    final at = RailTrack().at;
    expect(stationMetres.length, at.length);
    for (var i = 0; i < at.length; i++) {
      expect(stationMetres[i], closeTo(at[i], 1), reason: 'station $i');
    }
  });

  test('a long stretch takes longer than a short one', () {
    // Uttara South to Pallabi is 2.2 km; Pallabi to Mirpur 11 is 0.8 km.
    double gap(int i) => arrivalAfter(i + 1, south: true) - arrivalAfter(i, south: true);
    expect(gap(2), greaterThan(gap(3) * 1.5));
    // Even the shortest takes over a minute on the move, after the stop.
    expect(gap(3) - Timetable.dwellMinutes, greaterThan(1));
    // Northbound, the same stretch takes the same time.
    expect(arrivalAfter(2, south: false) - arrivalAfter(3, south: false), closeTo(gap(2), 1e-9));
  });

  test('a train stands at each station when the timetable says it gets there', () {
    for (var s = 0; s < lineSegments; s++) {
      expect(trainAt(480, 480 + arrivalAfter(s, south: true) + 0.2, south: true), s.toDouble(), reason: 'south $s');
    }
    for (var s = 1; s <= lineSegments; s++) {
      expect(trainAt(480, 480 + arrivalAfter(s, south: false) + 0.2, south: false), s.toDouble(), reason: 'north $s');
    }
    expect(trainAt(480, 480 + 38, south: true), lineSegments.toDouble());
  });

  test('between stations a train is part of the way along', () {
    final mid = (arrivalAfter(2, south: true) + Timetable.dwellMinutes + arrivalAfter(3, south: true)) / 2;
    expect(trainAt(480, 480 + mid, south: true), closeTo(2.5, 0.01));
  });

  test('no train on the line before it leaves or after it arrives', () {
    expect(trainAt(480, 479, south: true), isNull);
    expect(trainAt(480, 480 + 37, south: true), isNotNull);
    expect(trainAt(480, 480 + 38.5, south: true), isNull);
  });

  test('the next train at Farmgate in the morning peak is within 6 minutes', () {
    final m = nextAt(Timetable.forDay(sunday), 10, 8 * 60.0, south: true)!;
    expect(m, inInclusiveRange(0, 6.1));
  });

  test('the first train reaches Farmgate when its own run says', () {
    final m = nextAt(Timetable.forDay(sunday), 10, 6 * 60.0, south: true)!;
    expect(m, closeTo(30 + arrivalAfter(10, south: true), 1e-9));
  });

  test('no next train after the last one', () {
    expect(nextAt(Timetable.forDay(sunday), 0, 23 * 60.0, south: true), isNull);
  });

  test('the 3D page gets the same station times', () {
    final tt = live3dClock(DateTime(2026, 12, 13, 8), closed: false)['timetable']! as Map<String, Object?>;
    expect(tt['run'], 38);
    expect(tt['stops'], [for (var i = 0; i <= lineSegments; i++) arrivalAfter(i, south: true)]);
  });

  test('minute of the day', () {
    expect(minuteOfDay(DateTime(2026, 1, 1, 8, 30, 30)), closeTo(510.5, 1e-9));
  });
}
