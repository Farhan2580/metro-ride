import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:metro_sathi/data/line6_track.dart';
import 'package:metro_sathi/services/ride.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Metres between two points, near enough for Dhaka.
double metres((double, double) a, (double, double) b) {
  final dx = (a.$2 - b.$2) * 111320 * math.cos(a.$1 * math.pi / 180), dy = (a.$1 - b.$1) * 110540;
  return math.sqrt(dx * dx + dy * dy);
}

void main() {
  final track = RailTrack();

  test('a station sits on the line', () {
    final (along, off) = track.project(stationCoords[10].$1, stationCoords[10].$2); // Farmgate
    expect(off, lessThan(1));
    expect(along, closeTo(track.at[10], 1));
  });

  test('pointAt walks back to the station', () {
    final p = track.pointAt(track.at[5]); // Mirpur 10
    expect(p.$1, closeTo(stationCoords[5].$1, 1e-6));
    expect(p.$2, closeTo(stationCoords[5].$2, 1e-6));
  });

  test('the track follows the line as built: about 18.9 km end to end', () {
    expect(track.at.first, 0);
    expect(track.at.last, closeTo(18886, 60));
  });

  test('Bijoy Sarani station sits on Rokeya Sarani, where the line runs', () {
    expect(stationCoords[9].$2, closeTo(90.3831, 0.0005));
  });

  test('a point on a bend lies on the track', () {
    final p = line6Track[205]; // between Dhaka University and Secretariat
    expect(track.project(p.$1, p.$2).$2, lessThan(1));
  });

  test('heading: south below Uttara Center, east into Motijheel', () {
    expect(track.bearingAt((track.at[1] + track.at[2]) / 2), closeTo(math.pi, 0.35));
    expect(track.bearingAt((track.at[14] + track.at[15]) / 2), closeTo(math.pi / 2, 0.5));
  });

  test('pointAt carries on past the ends, for trains standing at a terminal', () {
    expect(metres(track.pointAt(track.at.last + 50), stationCoords.last), closeTo(50, 1));
    expect(metres(track.pointAt(-40), stationCoords.first), closeTo(40, 1));
  });

  test('ETA follows a train speeding up to about 80 km/h and braking', () {
    expect(etaSeconds(1260, 0), closeTo(88, 6)); // a typical stretch from a stand
    expect(etaSeconds(0, 10), 0);
    final braking = etaSeconds(250, 20); // already braking into the platform
    expect(braking, inInclusiveRange(20, 30));
    expect(etaSeconds(3000, 22), lessThan(etaSeconds(3000, 0)));
  });

  group('a ride', () {
    late RideController ride;
    late StreamController<Fix> fixes;
    late List<int> alerts;
    late DateTime now; // the wall clock the controller sees
    double? lastAlong;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      alerts = [];
      now = DateTime(2026, 12, 13, 9);
      lastAlong = null;
      ride = RideController(keepAwake: (_) async {}, onWake: alerts.add, clock: () => now);
      fixes = StreamController<Fix>();
      ride.startWith(fixes.stream);
    });

    tearDown(() async {
      await ride.stop();
      await fixes.close();
    });

    /// A reading at [along]; the clock moves on as long as the trip there takes.
    Future<void> at(double along, {double? kmh = 60, double accuracy = 8, Duration? after}) async {
      final last = lastAlong;
      final mps = (kmh ?? 60) / 3.6;
      now = now.add(after ??
          (last == null || mps < 0.5
              ? const Duration(seconds: 1)
              : Duration(milliseconds: math.max(1000, ((along - last).abs() / mps * 1000).round()))));
      lastAlong = along;
      final p = track.pointAt(along);
      fixes.add(Fix(p.$1, p.$2, kmh == null ? null : kmh / 3.6, accuracy: accuracy, time: now));
      await Future<void>.delayed(Duration.zero);
    }

    test('moving south from Agargaon makes Bijoy Sarani the next stop', () async {
      await at(track.at[8] + 50);
      await at(track.at[8] + 200);
      expect(ride.running, isTrue);
      expect(ride.south, isTrue);
      expect(ride.next, 9);
      expect(ride.distanceToNext, closeTo(track.at[9] - track.at[8] - 200, 1));
    });

    test('the wake-up alert fires once, inside 900 m of the stop', () async {
      ride.wakeAt = 9;
      await at(track.at[8] + 20);
      await at(track.at[9] - 1200);
      expect(alerts, isEmpty);
      await at(track.at[9] - 800);
      await at(track.at[9] - 500);
      expect(alerts, [9]);
      expect(ride.woken, isTrue);
    });

    test('standing at a platform reads as stopped there', () async {
      await at(track.at[10], kmh: 0);
      await at(track.at[10], kmh: 0);
      expect(ride.stoppedAt, 10);
    });

    test('stop ends the ride', () async {
      await at(track.at[3]);
      await ride.stop();
      expect(ride.running, isFalse);
    });

    test('a weak reading (worse than 75 m) does not move the train', () async {
      final a = track.at[5] + 300;
      await at(a);
      await at(a + 500, accuracy: 150);
      expect(ride.along, closeTo(a, 1));
      expect(ride.weak, isTrue);
      await at(a + 30);
      expect(ride.weak, isFalse);
    });

    test('a jump faster than any train is ignored', () async {
      final a = track.at[5] + 300;
      await at(a);
      await at(a + 800, after: const Duration(seconds: 5)); // 160 m/s
      expect(ride.along, closeTo(a, 1));
    });

    test('distance counts each metre once', () async {
      final a = track.at[2] + 200;
      for (var i = 0; i < 10; i++) {
        await at(a + i * 10, kmh: 36);
      }
      expect(ride.distance, closeTo(90, 1));
    });

    test('30 m of GPS wobble backwards does not turn the train round', () async {
      final a = track.at[6] + 100;
      for (var i = 0; i <= 6; i++) {
        await at(a + i * 50);
      }
      expect(ride.south, isTrue);
      await at(a + 270);
      expect(ride.south, isTrue);
    });

    test('with no speed from the phone, speed comes from the movement along the track', () async {
      final a = track.at[3] + 100;
      for (var i = 0; i < 6; i++) {
        await at(a + i * 200, kmh: null, after: const Duration(seconds: 10)); // 20 m/s
      }
      expect(ride.speed, closeTo(72, 8));
    });

    test('standing at Uttara North at the start, the train can only go toward Motijheel', () async {
      await at(track.at[0] + 20, kmh: 0);
      expect(ride.south, isTrue);
      expect(ride.next, 1);
    });

    /// A reading exactly where [along] is (plus [wobble]), a second after the last.
    Future<void> tick(double along, double? mps, {double wobble = 0, double accuracy = 6}) async {
      now = now.add(const Duration(seconds: 1));
      final p = track.pointAt(along + wobble);
      fixes.add(Fix(p.$1, p.$2, mps, accuracy: accuracy, time: now));
      await Future<void>.delayed(Duration.zero);
    }

    test('as the train speeds up, the speed shown keeps up with the phone\'s', () async {
      var s = track.at[4] + 100, v = 8.0;
      for (var i = 0; i < 14; i++) {
        s += v + 0.5;
        v += 1; // 1 m/s², about how hard a metro train speeds up
        await tick(s, v);
        if (i >= 3) expect((ride.speed - v * 3.6).abs(), lessThan(1.5), reason: 'at ${(v * 3.6).round()} km/h');
      }
    });

    test('wobbling readings shake neither the train nor its speed', () async {
      var s = track.at[5] + 100;
      for (var i = 0; i < 16; i++) {
        s += 20;
        await tick(s, 20, wobble: i.isEven ? 9 : -9, accuracy: 10);
        if (i >= 7) {
          expect(ride.along!, closeTo(s, 6));
          expect(ride.speed, closeTo(72, 1));
        }
      }
    });

    test('standing at a platform, the GPS speed\'s noise reads as 0', () async {
      final a = track.at[10];
      for (final (i, n) in [0.3, 0.55, 0.4, 0.5, 0.35].indexed) {
        await tick(a, n, wobble: i.isEven ? 3 : -3);
      }
      expect(ride.speed, 0);
      expect(ride.stoppedAt, 10);
    });

    test('one wild speed reading is ignored', () async {
      var s = track.at[6] + 100;
      for (var i = 0; i < 10; i++) {
        s += 20;
        await tick(s, i == 7 ? 35 : 20);
        if (i >= 5) expect(ride.speed, lessThan(75));
      }
    });

    test('three readings in a row are believed, however far off', () async {
      var s = track.at[6] + 100;
      for (var i = 0; i < 6; i++) {
        s += 10;
        await tick(s, 10);
      }
      for (var i = 0; i < 3; i++) {
        s += 25;
        await tick(s, 25);
      }
      expect(ride.speed, closeTo(90, 3));
    });

    /// Coming into Farmgate, standing [seconds], then moving off.
    Future<void> callAtFarmgate(int seconds) async {
      final a = track.at[10];
      await at(a - 400, kmh: 30);
      await at(a - 150, kmh: 20);
      await at(a - 40, kmh: 8);
      for (var t = 0; t <= seconds; t++) {
        await at(a, kmh: 0, after: const Duration(seconds: 1));
      }
      await at(a + 15, kmh: 8, after: const Duration(seconds: 2));
      await at(a + 60, kmh: 20);
    }

    test('a stop of 5 s or more is kept, with when the train came and went', () async {
      await callAtFarmgate(6);
      expect(ride.visits, hasLength(1));
      final v = ride.visits.single;
      expect(v.station, 10);
      expect(v.left, isNotNull);
      expect(v.left!.difference(v.arrived).inSeconds, inInclusiveRange(6, 9));
    });

    test('a 3 s halt is not a stop', () async {
      await callAtFarmgate(3);
      expect(ride.visits, isEmpty);
    });

    test('just after a stop the train is leaving it, until 300 m on', () async {
      await callAtFarmgate(6);
      expect(ride.leaving, 10);
      await at(track.at[10] + 200, kmh: 40);
      expect(ride.leaving, 10);
      await at(track.at[10] + 420, kmh: 50);
      expect(ride.leaving, isNull);
    });

    test('a real ride\'s stops are saved on the phone when it ends', () async {
      await callAtFarmgate(6);
      await ride.stop();
      final rides = await RideLog.load();
      expect(rides, hasLength(1));
      expect(rides.single.single.station, 10);
      expect(rides.single.single.left, isNotNull);
    });

    test('a simulated ride is not saved', () async {
      final first = fixes;
      fixes = StreamController<Fix>();
      ride.startWith(fixes.stream, simulating: true);
      unawaited(first.close());
      await callAtFarmgate(6);
      await ride.stop();
      expect(await RideLog.load(), isEmpty);
    });

    test('location switched off mid-ride: the ride waits, then carries on', () async {
      final status = StreamController<bool>();
      final later = StreamController<Fix>();
      ride.watchLocation(status.stream, () => later.stream);
      await at(track.at[3] + 100);
      await at(track.at[3] + 300);
      final walked = ride.distance;
      // Switching location off ends the phone's readings with an error.
      fixes.addError(const LocationServiceDisabledException());
      status.add(false);
      await Future<void>.delayed(Duration.zero);
      expect(ride.locationOff, isTrue);
      expect(ride.running, isTrue);
      status.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(ride.locationOff, isFalse);
      now = now.add(const Duration(seconds: 9));
      final p = track.pointAt(track.at[3] + 450);
      later.add(Fix(p.$1, p.$2, 16.7, accuracy: 6, time: now));
      await Future<void>.delayed(Duration.zero);
      expect(ride.along!, closeTo(track.at[3] + 450, 10));
      expect(ride.distance, greaterThan(walked));
      await status.close();
      await later.close();
    });

    test('between readings the train glides on, for up to 3 s', () async {
      final a = track.at[11] + 150;
      for (var i = 0; i < 7; i++) {
        await at(a + i * 20, kmh: 72);
      }
      final last = ride.along!;
      expect(ride.alongAt(now.add(const Duration(seconds: 1)))!, closeTo(last + 20, 2.5));
      expect(ride.alongAt(now.add(const Duration(seconds: 30)))!, closeTo(last + 60, 7));
    });
  });
}
