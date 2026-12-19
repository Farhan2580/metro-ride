// Ride mode's brain: Line 6 as a track, the phone's GPS fixes laid onto it,
// and what follows from them: direction, next stop, distance, speed, and the
// wake-up alert. Lives outside the Ride tab so a ride keeps going while the
// rider looks at other tabs. Track and station positions: OpenStreetMap
// (data/line6_track.dart).

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/line6_track.dart';
import '../data/stations.dart';
import 'location_gate.dart';
import 'ride_alerts.dart';
import 'sounds.dart';

export '../data/line6_track.dart' show stationCoords;

/// Line 6 as it is built (from OpenStreetMap), measured in metres from
/// Uttara North along the track.
class RailTrack {
  static const _lat0 = 23.8;
  static final _kx = 111320 * math.cos(_lat0 * math.pi / 180);
  static const _ky = 110540.0;
  static (double, double) _xy(double lat, double lon) => (lon * _kx, lat * _ky);

  final List<(double, double)> _p = [for (final q in line6Track) _xy(q.$1, q.$2)];

  /// Metres from Uttara North to each point of the track.
  final List<double> _d = [0];

  /// Metres from Uttara North to each station.
  final List<double> at = [];

  RailTrack() {
    for (var i = 1; i < _p.length; i++) {
      _d.add(_d.last + math.sqrt(math.pow(_p[i].$1 - _p[i - 1].$1, 2) + math.pow(_p[i].$2 - _p[i - 1].$2, 2)));
    }
    for (final s in stationCoords) {
      at.add(project(s.$1, s.$2).$1);
    }
  }

  /// The whole line, end to end.
  double get length => _d.last;

  /// Metres along the line nearest to a point, and how far the point is from the line.
  (double along, double off) project(double lat, double lon) {
    final p = _xy(lat, lon);
    var best = (0.0, double.infinity);
    for (var i = 0; i + 1 < _p.length; i++) {
      final a = _p[i], b = _p[i + 1];
      final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
      final t = (((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / (dx * dx + dy * dy)).clamp(0.0, 1.0);
      final off = math.sqrt(math.pow(a.$1 + t * dx - p.$1, 2) + math.pow(a.$2 + t * dy - p.$2, 2));
      if (off < best.$2) best = (_d[i] + t * (_d[i + 1] - _d[i]), off);
    }
    return best;
  }

  /// The point that many metres along the line. Past either end it carries
  /// straight on, so a train standing at a terminal keeps its full length.
  (double, double) pointAt(double along) {
    // The piece of track holding [along]: the first or last one past the ends.
    var lo = 0, hi = _d.length - 2;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (_d[mid] <= along) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    final a = _p[lo], b = _p[lo + 1];
    final t = (along - _d[lo]) / (_d[lo + 1] - _d[lo]);
    return ((a.$2 + t * (b.$2 - a.$2)) / _ky, (a.$1 + t * (b.$1 - a.$1)) / _kx);
  }

  /// Which way the track heads at [along], toward Motijheel: radians
  /// clockwise from north, 0 to 2π. Taken over [span] metres either side so
  /// it turns smoothly through bends.
  double bearingAt(double along, {double span = 15}) {
    final a = _xy(pointAt(along - span).$1, pointAt(along - span).$2);
    final b = _xy(pointAt(along + span).$1, pointAt(along + span).$2);
    final h = math.atan2(b.$1 - a.$1, b.$2 - a.$2);
    return h < 0 ? h + 2 * math.pi : h;
  }
}

/// One reading: where the phone is and how fast it moves.
class Fix {
  final double lat, lon;

  /// The phone's own speed reading; null when it has none.
  final double? speedMps;

  /// How far off the reading may be, in metres.
  final double accuracy;

  /// When the reading was taken; null means "as it arrives".
  final DateTime? time;

  const Fix(this.lat, this.lon, this.speedMps, {this.accuracy = 10, this.time});
}

/// Where the train is along the line and how fast it goes, from readings that
/// each carry some error: a Kalman filter on place (m) and speed (m/s, plus
/// toward Motijheel). Each reading counts for as much as the phone is sure
/// of it, and the train can't change speed faster than a train can.
class TrackFilter {
  /// How hard a train may speed up or brake, as the filter allows for (m/s²).
  static const accel = 1.0;

  double s = 0, v = 0;
  double _pss = 0, _psv = 0, _pvv = 0;

  void reset(double s, double v, {double sdS = 10, double sdV = 1}) {
    this.s = s;
    this.v = v;
    _pss = sdS * sdS;
    _psv = 0;
    _pvv = sdV * sdV;
  }

  /// Runs the train on for [dt] seconds, less sure of it the longer it runs.
  void predict(double dt) {
    if (dt <= 0) return;
    s += v * dt;
    const q = accel * accel;
    final dt2 = dt * dt;
    _pss += 2 * dt * _psv + dt2 * _pvv + q * dt2 * dt2 / 4;
    _psv += dt * _pvv + q * dt2 * dt / 2;
    _pvv += q * dt2;
  }

  /// A place reading [z], off by [sd] metres or so.
  void position(double z, double sd) {
    final r = sd * sd, k0 = _pss / (_pss + r), k1 = _psv / (_pss + r);
    final e = z - s;
    s += k0 * e;
    v += k1 * e;
    final psv = _psv;
    _pss *= 1 - k0;
    _psv *= 1 - k0;
    _pvv -= k1 * psv;
  }

  /// A speed reading [z], off by [sd] m/s or so. False, and ignored, when it
  /// is too far from what the filter expects to be believed.
  bool speed(double z, double sd) {
    final r = sd * sd, e = z - v;
    if (e.abs() > 4 && e.abs() > 3 * math.sqrt(_pvv + r)) return false;
    final k0 = _psv / (_pvv + r), k1 = _pvv / (_pvv + r);
    s += k0 * e;
    v += k1 * e;
    final psv = _psv;
    _pss -= k0 * psv;
    _psv *= 1 - k1;
    _pvv *= 1 - k1;
    return true;
  }

  /// The train is standing: no speed, and sure of it.
  void stand() {
    v = 0;
    _psv = 0;
    _pvv = 0.01;
  }
}

/// One stop on a ride: the station, when the train came to a stand there and
/// when it moved off (null while it's still there).
class StopVisit {
  final int station;
  final DateTime arrived;
  DateTime? left;
  StopVisit(this.station, this.arrived, [this.left]);

  Map<String, Object?> toJson() =>
      {'station': station, 'arrived': arrived.toIso8601String(), 'left': left?.toIso8601String()};

  factory StopVisit.fromJson(Map<String, dynamic> j) => StopVisit(
        j['station'] as int,
        DateTime.parse(j['arrived'] as String),
        j['left'] == null ? null : DateTime.parse(j['left'] as String),
      );
}

/// Real rides' stops, kept on this phone (the last 30) so the timetable can
/// be checked against them later. Nothing is sent anywhere.
class RideLog {
  static const _key = 'ride_log';
  static const keep = 30;

  static Future<void> save(List<StopVisit> visits) async {
    if (visits.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final rides = [
      ...?prefs.getStringList(_key),
      jsonEncode([for (final v in visits) v.toJson()])
    ];
    await prefs.setStringList(_key, rides.length > keep ? rides.sublist(rides.length - keep) : rides);
  }

  /// Oldest first.
  static Future<List<List<StopVisit>>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final r in prefs.getStringList(_key) ?? const <String>[])
        [for (final v in jsonDecode(r) as List) StopVisit.fromJson(v as Map<String, dynamic>)],
    ];
  }
}

/// Seconds for a Line 6 train going [v] m/s to cover [d] metres and stop
/// there: it speeds up to about 80 km/h and brakes evenly into the platform.
int etaSeconds(double d, double v) {
  const accel = 0.75, brake = 0.75, top = 22.2; // m/s², m/s
  if (d <= 0) return 0;
  final u = v.clamp(0.0, top);
  // Already inside braking distance: slows evenly to the platform.
  if (d <= u * u / (2 * brake)) return u <= 0 ? 0 : (2 * d / u).round();
  // The highest speed it reaches before it has to brake.
  final peak = math.sqrt((2 * accel * brake * d + brake * u * u) / (accel + brake));
  if (peak <= top) return ((peak - u) / accel + peak / brake).round();
  final speedingUp = (top * top - u * u) / (2 * accel), slowing = top * top / (2 * brake);
  return ((top - u) / accel + (d - speedingUp - slowing) / top + top / brake).round();
}

/// A pretend trip from Uttara North to Motijheel, for trying Ride at home:
/// speeds up to 80 km/h, slows into each station, waits there. [pace] runs
/// it faster than life; each reading carries the pretend trip's own time.
Stream<Fix> simulatedRide(RailTrack track, {double pace = 4}) async* {
  const accel = 0.9, top = 22.0, dwell = 20.0; // m/s², m/s (80 km/h), s
  var k = 0, s = 0.0, v = 0.0, wait = 6.0;
  const tick = Duration(milliseconds: 500);
  var clock = DateTime.now();
  while (k < stationCoords.length - 1) {
    await Future<void>.delayed(tick);
    final dt = tick.inMilliseconds / 1000 * pace;
    clock = clock.add(Duration(milliseconds: (dt * 1000).round()));
    final seg = track.at[k + 1] - track.at[k];
    if (wait > 0) {
      wait -= dt;
      v = 0;
    } else {
      final brake = v * v / (2 * accel);
      v = seg - s <= brake + 5 ? math.max(v - accel * dt, 1.5) : math.min(v + accel * dt, top);
      s += v * dt;
      if (s >= seg) {
        k++;
        s = 0;
        v = 0;
        wait = dwell;
      }
    }
    final p = track.pointAt(track.at[k] + s);
    yield Fix(p.$1, p.$2, v, accuracy: 5, time: clock);
  }
}

class RideController extends ChangeNotifier {
  final Future<void> Function(bool on) _keepAwake;
  final void Function(int station) _onWake;

  final DateTime Function() _clock;
  final Future<void> Function(List<StopVisit> visits) _saveLog;

  RideController({
    required Future<void> Function(bool on) keepAwake,
    required void Function(int station) onWake,
    DateTime Function()? clock,
    Future<void> Function(List<StopVisit> visits)? saveLog,
  })  : _keepAwake = keepAwake,
        _onWake = onWake,
        _clock = clock ?? DateTime.now,
        _saveLog = saveLog ?? RideLog.save;

  /// Readings worse than this (metres) don't move the train.
  static const maxAccuracy = 75.0;

  /// Faster than any Line 6 train (m/s, about 144 km/h): a bad reading.
  static const maxTrainMps = 40.0;

  /// Below this phone speed (m/s) on two readings running, the train stands.
  static const standMps = 0.6;

  /// How far off the phone's own speed reading may be (m/s).
  static const speedSd = 0.5;

  /// The app's ride: keeps the screen on and buzzes for the alert.
  static final instance = RideController(
    keepAwake: (on) async {
      try {
        on ? await WakelockPlus.enable() : await WakelockPlus.disable();
      } catch (_) {
        // Keeping the screen on is a nicety; a ride works without it.
      }
    },
    onWake: (station) {
      for (var i = 0; i < 6; i++) {
        Future<void>.delayed(Duration(milliseconds: 450 * i), HapticFeedback.vibrate);
      }
      Sounds.instance.play(Sound.alarm);
      // Also as a notification, which reaches a locked phone.
      RideAlerts.wake(openStations[station].name).catchError((Object _) {});
    },
  );

  final track = RailTrack();
  StreamSubscription<Fix>? _sub;

  bool get running => _sub != null;
  bool simulating = false;

  /// Location was switched off mid-ride: the ride waits for it to come back.
  bool locationOff = false;
  StreamSubscription<bool>? _statusSub;

  double? along; // metres from Uttara North
  double off = 0; // metres from the line
  double speed = 0; // km/h, smoothed
  bool? south; // toward Motijheel; null until the train has moved
  bool manualDirection = false;
  DateTime? started;
  double peak = 0, distance = 0;

  /// The last reading's accuracy in metres, and whether it was too poor to use.
  double? accuracy;
  bool weak = false;

  final _filter = TrackFilter();
  bool _ready = false; // the filter starts once the way is known
  double? _raw; // the last reading's own place on the line
  int _slow = 0; // readings running under standMps
  int _rejected = 0; // speed readings running the filter didn't believe

  /// This ride's stops, in order.
  final visits = <StopVisit>[];
  int? _stillAt; // the station the train stands at, and since when
  DateTime? _stillSince;

  double? _anchor; // where the last 60 m of steady movement began
  DateTime? _fixTime; // the last used reading's own time
  DateTime? _wallAt; // when it arrived
  double _pace = 1; // reading time per wall-clock second (the simulation runs fast)

  /// How many seconds of the trip pass per second on the clock: 1 on a real
  /// ride, more in the simulation. Lets the screen move at the trip's pace.
  double get pace => _pace;

  int? _wakeAt;
  bool woken = false;
  int? get wakeAt => _wakeAt;
  set wakeAt(int? station) {
    _wakeAt = station;
    woken = false;
    notifyListeners();
  }

  /// Starts a ride from the phone's GPS, first asking for whatever location
  /// still needs. Returns what's still wrong, or null.
  Future<LocationProblem?> startGps({LocationGate? gate}) async {
    final problem = await (gate ?? LocationGate.instance).ensure();
    if (problem != null) return problem;
    await RideAlerts.askPermission().catchError((Object _) {});
    // On Android the ride runs in a foreground service with its own
    // notification, so it keeps going (and can alert) with the screen locked.
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Your ride is running',
              notificationText: 'Following your trip on Line 6 for your stop alert',
              notificationChannelName: 'Ride mode',
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0);
    Stream<Fix> positions() => Geolocator.getPositionStream(locationSettings: settings).map((pos) => Fix(
          pos.latitude,
          pos.longitude,
          // A zero speed with no accuracy means the phone has no speed reading.
          pos.speed > 0 || pos.speedAccuracy > 0 ? math.max(0.0, pos.speed) : null,
          accuracy: pos.accuracy,
          time: pos.timestamp,
        ));
    startWith(positions());
    watchLocation(Geolocator.getServiceStatusStream().map((s) => s == ServiceStatus.enabled), positions);
    return null;
  }

  /// Follows location being switched off and on during a ride. Off, the ride
  /// waits, keeping its place and figures; back on, it carries on from
  /// fresh [fixes].
  @visibleForTesting
  void watchLocation(Stream<bool> on, Stream<Fix> Function() fixes) {
    _statusSub?.cancel();
    _statusSub = on.listen((isOn) async {
      if (!running || isOn != locationOff) return;
      locationOff = !isOn;
      if (isOn) {
        // A fresh stream: the old one may have ended when location went off.
        final old = _sub;
        await old?.cancel();
        // Unless the ride was stopped, or another began, meanwhile.
        if (old != null && _sub == old) _listen(fixes());
      }
      notifyListeners();
    });
  }

  void _listen(Stream<Fix> fixes) {
    _sub = fixes.listen(onFix, onError: (Object e) {
      if (e is LocationServiceDisabledException && !locationOff) {
        locationOff = true;
        notifyListeners();
      }
    }, onDone: () {
      // Location went off: wait for it. Otherwise the simulation reached
      // the end of the line.
      if (locationOff) return;
      _sub = null;
      _statusSub?.cancel();
      _statusSub = null;
      _keepAwake(false);
      notifyListeners();
    });
  }

  void simulate() => startWith(simulatedRide(track), simulating: true);

  /// Starts a ride from any stream of fixes (GPS, the simulation, or a test).
  void startWith(Stream<Fix> fixes, {bool simulating = false}) {
    _sub?.cancel();
    _statusSub?.cancel();
    _statusSub = null;
    locationOff = false;
    _keepAwake(true);
    this.simulating = simulating;
    started = _clock();
    peak = distance = speed = 0;
    along = _anchor = accuracy = _raw = null;
    _ready = false;
    _slow = _rejected = 0;
    visits.clear();
    _stillAt = _stillSince = null;
    _fixTime = _wallAt = null;
    _pace = 1;
    weak = woken = false;
    if (!manualDirection) south = null;
    _listen(fixes);
    notifyListeners();
  }

  Future<void> stop() async {
    final wasRunning = _sub != null;
    await _sub?.cancel();
    _sub = null;
    await _statusSub?.cancel();
    _statusSub = null;
    locationOff = false;
    await _keepAwake(false);
    // A real ride's stops are kept for checking the timetable.
    if (wasRunning && !simulating && visits.isNotEmpty) {
      await _saveLog(List.of(visits)).catchError((Object _) {});
    }
    notifyListeners();
  }

  void reverse() {
    manualDirection = true;
    south = !(south ?? false);
    notifyListeners();
  }

  @visibleForTesting
  void onFix(Fix f) {
    final wall = _clock();
    accuracy = f.accuracy;
    // Too vague to place the train: say so and keep the last good place.
    if (f.accuracy > maxAccuracy) {
      weak = true;
      notifyListeners();
      return;
    }
    final (a, o) = track.project(f.lat, f.lon);
    final prev = _raw, prevTime = _fixTime, prevWall = _wallAt;
    final time = f.time ?? wall;
    final dt = prevTime == null ? 0.0 : time.difference(prevTime).inMilliseconds / 1000;
    final moved = prev == null ? 0.0 : a - prev;
    // A jump no train could make is a bad reading.
    if (prev != null && dt > 0 && moved.abs() > 2 * f.accuracy + 30 && moved.abs() / dt > maxTrainMps) {
      notifyListeners();
      return;
    }
    weak = false;
    off = o;

    // Direction: only after 60 m of steady movement, so wobble can't flip it.
    final anchor = _anchor;
    if (anchor == null) {
      _anchor = a;
    } else if ((a - anchor).abs() >= 60) {
      if (!manualDirection) south = a > anchor;
      _anchor = a;
    }
    // At a terminal there's only one way to go.
    if (south == null && !manualDirection) {
      if ((a - track.at.first).abs() < 150) south = true;
      if ((a - track.at.last).abs() < 150) south = false;
    }

    // Standing: the phone's own speed under standMps on two readings running.
    final mps = f.speedMps;
    _slow = mps != null && mps < standMps ? _slow + 1 : 0;
    final standing = _slow >= 2;

    // Place and speed through the filter, once the way is known; before
    // that, as read.
    final s = south;
    final sign = s == null ? 0.0 : (s ? 1.0 : -1.0);
    final sd = math.max(f.accuracy, 3.0);
    final trackMps = prev != null && dt >= 0.5 && moved.abs() >= math.max(15.0, f.accuracy) ? moved.abs() / dt : null;
    if (!_ready) {
      if (sign != 0) {
        _filter.reset(a, sign * (standing ? 0 : mps ?? trackMps ?? 0), sdS: sd, sdV: mps != null ? speedSd : 3);
        _ready = true;
      }
    } else {
      _filter.predict(dt);
      if (standing) {
        _filter.stand();
        // Standing, the place holds unless a reading is clearly elsewhere.
        if ((a - _filter.s).abs() > 2 * sd + 10) _filter.position(a, sd);
      } else {
        _filter.position(a, sd);
        if (mps != null) {
          if (_filter.speed(sign * mps, speedSd)) {
            _rejected = 0;
          } else if (++_rejected >= 3) {
            // Three running can't all be wrong: start again from them.
            _filter.reset(a, sign * mps, sdS: sd, sdV: speedSd);
            _rejected = 0;
          }
        }
      }
    }
    speed = standing
        ? 0
        : _ready
            ? (_filter.v * sign).clamp(0.0, maxTrainMps) * 3.6
            : (mps ?? trackMps ?? 0) * 3.6;
    peak = math.max(peak, speed);

    // Each metre once; standing still, the wobble doesn't count.
    if (prev != null && o < 400 && (speed > 5 || moved.abs() >= 20)) distance += moved.abs();

    if (prevWall != null && dt > 0) {
      final dw = wall.difference(prevWall).inMilliseconds / 1000;
      if (dw > 0.05) _pace = (dt / dw).clamp(0.5, 8.0);
    }
    _fixTime = time;
    _wallAt = wall;
    _raw = a;
    along = _ready ? _filter.s : a;
    _trackStops(time, still: mps != null ? mps < standMps : speed < 3);
    _checkWake();
    notifyListeners();
  }

  /// Where the train probably is at [now], between readings: it carries on at
  /// its pace for up to 3 s, never past the next stop. Lets the screen move
  /// smoothly while GPS updates once a second.
  double? alongAt(DateTime now) {
    final a = along, w = _wallAt, s = south;
    if (a == null || w == null || s == null || speed < 3) return a;
    final dt = (now.difference(w).inMilliseconds / 1000).clamp(0.0, 3.0);
    final p = a + (s ? 1 : -1) * speed / 3.6 * _pace * dt;
    final n = next;
    if (n == null) return p;
    return s ? math.min(p, track.at[n]) : math.max(p, track.at[n]);
  }

  bool get onLine => along != null && off < 400;

  int? get next {
    final a = along, s = south;
    if (a == null || s == null) return null;
    if (s) {
      for (var i = 0; i < track.at.length; i++) {
        if (track.at[i] > a + 40) return i;
      }
    } else {
      for (var i = track.at.length - 1; i >= 0; i--) {
        if (track.at[i] < a - 40) return i;
      }
    }
    return null;
  }

  /// Metres to the next stop.
  double? get distanceToNext {
    final n = next, a = along;
    return n == null || a == null ? null : (track.at[n] - a).abs();
  }

  /// Seconds to the next stop, from how a train speeds up and brakes.
  int? get secondsToNext {
    final d = distanceToNext;
    return d == null ? null : etaSeconds(d, speed / 3.6);
  }

  /// How far along the stretch to the next stop, 0 to 1.
  double get progress {
    final n = next, a = along, s = south;
    if (n == null || a == null || s == null) return 0;
    final from = s ? n - 1 : n + 1;
    if (from < 0 || from >= track.at.length) return 0;
    return ((a - track.at[from]).abs() / (track.at[n] - track.at[from]).abs()).clamp(0.0, 1.0);
  }

  /// The station the train stands at, if it's stopped at one.
  int? get stoppedAt {
    final a = along;
    if (a == null || speed > 3) return null;
    for (var i = 0; i < track.at.length; i++) {
      if ((track.at[i] - a).abs() < 120) return i;
    }
    return null;
  }

  /// 5 s standing within 100 m of a station is a stop there; moving off ends it.
  void _trackStops(DateTime time, {required bool still}) {
    final a = along!;
    var i = 0;
    for (var k = 1; k < track.at.length; k++) {
      if ((track.at[k] - a).abs() < (track.at[i] - a).abs()) i = k;
    }
    final open = visits.isNotEmpty && visits.last.left == null ? visits.last : null;
    if (still && (track.at[i] - a).abs() < 100) {
      if (_stillAt != i) {
        _stillAt = i;
        _stillSince = time;
      }
      if (open == null && time.difference(_stillSince!) >= const Duration(seconds: 5)) {
        visits.add(StopVisit(i, _stillSince!));
      }
    } else {
      _stillAt = null;
      if (open != null && !still) open.left = time;
    }
  }

  /// The station the train has just left, until it's 300 m on.
  int? get leaving {
    final a = along;
    if (a == null || visits.isEmpty) return null;
    final last = visits.last;
    if (last.left == null) return null;
    return (track.at[last.station] - a).abs() < 300 ? last.station : null;
  }

  void _checkWake() {
    final w = _wakeAt, n = next, a = along;
    if (w == null || n == null || a == null || woken) return;
    if (n == w && (track.at[n] - a).abs() < 900) {
      woken = true;
      _onWake(w);
    }
  }
}
