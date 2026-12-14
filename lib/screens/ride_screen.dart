// Ride: for when you're on the train. Speed, direction, next stop and a
// wake-up alert for your station, from the phone's own GPS (Line 6 is
// elevated, so GPS works). The ride itself lives in RideController, so it
// keeps going on other tabs. "Simulate a ride" plays a pretend trip.
//
// The cockpit at the top is the view from the front of the train: the rails
// bend the way the real track bends ahead, and the next station's platforms
// rise beside them as the train comes in. Between GPS readings (once a
// second) the train glides on at its pace, so nothing jumps.

import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../data/stations.dart';
import '../services/location_gate.dart';
import '../services/ride.dart';
import '../theme.dart';
import '../widgets/metro_card.dart' show SkyMood, moodAt;
import '../widgets/motion.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);
const _live = Color(0xFF3BE3A8);

String _km(double metres) {
  final km = metres / 1000;
  return '${km.toStringAsFixed(km < 1 ? 2 : 1)} km';
}

String _eta(int s) => s < 15
    ? 'Arriving'
    : s < 60
        ? '$s s'
        : '${s ~/ 60} min ${(s % 60).toString().padLeft(2, '0')} s';

/// Builds the cockpit at the top of Ride from the ride, what it says, its
/// colour, the GPS line and whether the train is moving.
typedef CockpitBuilder = Widget Function(RideController ride, String status, Color tone, String? gps, bool live);

class RideScreen extends StatefulWidget {
  /// The ride to show; the app's own by default.
  final RideController? controller;

  /// The cockpit; the drawn one by default.
  final CockpitBuilder? cockpit;

  /// The phone's location switch and permission; its own by default.
  final LocationGate? gate;
  const RideScreen({super.key, this.controller, this.cockpit, this.gate});

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  RideController get ride => widget.controller ?? RideController.instance;
  LocationGate get _gate => widget.gate ?? LocationGate.instance;
  LocationProblem? _problem;
  final _names = openStations.map((s) => s.name).toList();

  Future<void> _startGps() async {
    setState(() => _problem = null);
    final problem = await ride.startGps(gate: _gate);
    if (mounted) setState(() => _problem = problem);
  }

  /// The problem's own fix: switch location on, ask again, or open settings.
  Future<void> _fix(LocationProblem problem) async {
    switch (problem) {
      case LocationProblem.off:
        if (await _gate.turnOn()) await _startGps();
      case LocationProblem.denied:
        await _startGps();
      case LocationProblem.deniedForever || LocationProblem.approximate:
        await _gate.openSettings();
    }
  }

  Future<void> _pickWake() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Buzz me before…', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          for (var i = 0; i < _names.length; i++)
            ListTile(title: Text(_names[i]), onTap: () => Navigator.of(ctx).pop(i)),
        ],
      ),
    );
    if (picked != null) ride.wakeAt = picked;
  }

  static String _elapsed(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ride,
      builder: (context, _) {
        final running = ride.running;
        final stopped = ride.stoppedAt;
        // What the cockpit says, and in which colour.
        final (String status, Color tone) = !running
            ? ('Not started', brandAmber)
            : ride.locationOff
                ? ('Location is off', brandAmber)
                : ride.weak
                    ? ('Weak GPS signal', brandAmber)
                    : ride.along == null
                        ? ('Finding you…', brandAmber)
                        : !ride.onLine
                            ? ('Not on Line 6', brandAmber)
                            : stopped != null
                                ? ('At ${_names[stopped]}', brandAmber)
                                : ride.speed < 3
                                    ? ('Stopped', brandAmber)
                                    : ride.leaving != null
                                        ? ('Leaving ${_names[ride.leaving!]}', _live)
                                        : ('Moving', _live);
        final gps = !running
            ? null
            : ride.simulating
                ? 'Simulated'
                : ride.accuracy == null || ride.weak
                    ? null
                    : 'GPS ±${ride.accuracy!.round()} m';
        final wakeAt = ride.wakeAt;
        final wakeNow = ride.woken && wakeAt != null;

        return Scaffold(
          appBar: AppBar(title: const Text('Ride', style: TextStyle(fontWeight: FontWeight.w800))),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                child: wakeNow
                    ? _WakeBanner(station: _names[wakeAt], onDone: () => ride.wakeAt = null)
                    : const SizedBox(width: double.infinity),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                child: running && ride.locationOff
                    ? _LocationOffBanner(onTurnOn: () => _gate.turnOn())
                    : const SizedBox(width: double.infinity),
              ),
              Reveal(
                once: 'ride-cockpit',
                order: 0,
                child: Semantics(
                  label: running ? '$status, ${ride.speed.round()} kilometres an hour' : 'Ride not started',
                  child: widget.cockpit?.call(ride, status, tone, gps, running && tone == _live) ??
                      _Cockpit(ride: ride, status: status, tone: tone, gps: gps, live: running && tone == _live),
                ),
              ),
              const SizedBox(height: 14),
              AnimatedSize(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: running
                    ? const SizedBox(width: double.infinity)
                    : Reveal(
                        once: 'ride-start',
                        order: 1,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Pressable(
                                child: FilledButton.icon(
                                  onPressed: _startGps,
                                  icon: const Icon(Icons.my_location),
                                  label: const Text('Start ride'),
                                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                                ),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: ride.simulate,
                                icon: const Icon(Icons.play_circle_outline),
                                label: const Text('Simulate a ride'),
                                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                              ),
                              if (_problem case final p?) ...[
                                const SizedBox(height: 10),
                                _LocationProblemCard(problem: p, onFix: () => _fix(p)),
                              ],
                            ],
                          ),
                        ),
                      ),
              ),
              Reveal(once: 'ride-next', order: 2, child: _NextStop(ride: ride, names: _names)),
              const SizedBox(height: 12),
              Reveal(
                once: 'ride-alert',
                order: 3,
                child: _AlertCard(
                    station: wakeAt == null ? null : _names[wakeAt],
                    onTap: _pickWake,
                    onClear: () => ride.wakeAt = null),
              ),
              const SizedBox(height: 12),
              Reveal(
                once: 'ride-stats',
                order: 4,
                child: _Panel(
                  child: Row(
                    children: [
                      Expanded(child: _Stat(value: ride.peak, format: (v) => '${v.round()} km/h', label: 'Top speed')),
                      Expanded(
                        child: _Stat(
                            value: ride.distance,
                            format: (v) => '${(v / 1000).toStringAsFixed(1)} km',
                            label: 'Distance'),
                      ),
                      Expanded(
                        child: _Stat.text(
                          ride.started == null || !running
                              ? '0:00'
                              : _elapsed(DateTime.now().difference(ride.started!)),
                          label: 'Time',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (running)
                OutlinedButton.icon(
                  onPressed: ride.stop,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text(ride.simulating ? 'Stop the simulation' : 'End ride'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: const Color(0xFF9A3412),
                    side: const BorderSide(color: Color(0xFFF1C9B5)),
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                'Speed and position come from your phone\'s GPS, only while a ride is running. '
                'Track and stations: OpenStreetMap.',
                style: TextStyle(fontSize: 12, color: _muted, height: 1.4),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------- next stop

/// Which way, the next stop, where the train is between stations, and how
/// far and how long to go.
class _NextStop extends StatelessWidget {
  final RideController ride;
  final List<String> names;
  const _NextStop({required this.ride, required this.names});

  @override
  Widget build(BuildContext context) {
    final next = ride.next;
    final south = ride.south;
    final dist = ride.distanceToNext;
    final eta = ride.secondsToNext;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedRotation(
                turns: south == false ? 0.5 : 0,
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeInOutCubic,
                child: Icon(south == null ? Icons.unfold_more : Icons.south, size: 18, color: brandGreen),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  south == null ? 'Direction not known yet' : 'Towards ${south ? 'Motijheel' : 'Uttara North'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _muted),
                ),
              ),
              IconButton(
                tooltip: 'Reverse direction',
                visualDensity: VisualDensity.compact,
                onPressed: ride.reverse,
                icon: const Icon(Icons.swap_vert, size: 20, color: brandGreen),
              ),
            ],
          ),
          const Text('Next stop', style: TextStyle(fontSize: 12.5, color: _muted)),
          const SizedBox(height: 2),
          _SlideUp(
            text: next == null ? '—' : names[next],
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: _ink, height: 1.15),
          ),
          const SizedBox(height: 12),
          AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            child: next == null || ride.along == null
                ? const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text('Your stops show here once the train is moving.',
                        style: TextStyle(fontSize: 13, color: _muted, height: 1.35)),
                  )
                : _RouteStrip(ride: ride, names: names),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _Figure(icon: Icons.straighten, value: dist == null ? '—' : _km(dist), label: 'to go')),
              Expanded(
                child: _Figure(icon: Icons.schedule, value: eta == null ? '—' : _eta(eta), label: 'to arrive'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Text that slides up and fades when it changes: the old line leaves
/// upward, the new one rises in from below.
class _SlideUp extends StatelessWidget {
  final String text;
  final TextStyle style;
  const _SlideUp({required this.text, required this.style});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: const Cubic(0.16, 1, 0.3, 1),
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.centerLeft, children: [...previous, if (current != null) current]),
      transitionBuilder: (child, a) {
        final incoming = child.key == ValueKey(text);
        return ClipRect(
          child: SlideTransition(
            position: Tween(begin: Offset(0, incoming ? 0.6 : -0.6), end: Offset.zero).animate(a),
            child: FadeTransition(opacity: a, child: child),
          ),
        );
      },
      child: Text(text, key: ValueKey(text), maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    );
  }
}

/// The line as a strip at its real spacing, sliding past a gliding train:
/// stations behind fill in green, the next one is ringed, and the stop with
/// the alarm is amber.
class _RouteStrip extends StatefulWidget {
  final RideController ride;
  final List<String> names;
  const _RouteStrip({required this.ride, required this.names});

  @override
  State<_RouteStrip> createState() => _RouteStripState();
}

class _RouteStripState extends State<_RouteStrip> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = ValueNotifier<double>(0); // seconds, for the glide and the pulse

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((t) => _frame.value = t.inMicroseconds / 1e6)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ride;
    final n = r.next!;
    final south = r.south ?? true;
    final from = south ? n - 1 : n + 1;
    final dist = r.distanceToNext;
    final label = from >= 0 && from < widget.names.length
        ? 'Between ${widget.names[from]} and ${widget.names[n]}${dist == null ? '' : ', ${_km(dist)} to go'}'
        : 'Heading to ${widget.names[n]}';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: 58,
        width: double.infinity,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _StripPainter(r, widget.names, _frame, MediaQuery.textScalerOf(context)),
          ),
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  final RideController ride;
  final List<String> names;
  final ValueNotifier<double> frame;
  final TextScaler scaler;
  _StripPainter(this.ride, this.names, this.frame, this.scaler) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size s) {
    final a = ride.alongAt(DateTime.now()) ?? ride.along;
    if (a == null) return;
    final w = s.width;
    final dir = ride.south == false ? -1.0 : 1.0;
    final trainX = w * 0.30, ppm = w * 0.62 / 1000, lineY = 16.0;
    double xOf(double m) => trainX + (m - a) * dir * ppm;
    final at = ride.track.at;

    Paint stroke(Color c, double width) => Paint()
      ..color = c
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    // Ahead in mist, behind in green.
    canvas.drawLine(Offset(trainX, lineY), Offset(w, lineY), stroke(_mist, 4));
    canvas.drawLine(Offset(0, lineY), Offset(trainX, lineY), stroke(brandGreen, 4));

    final next = ride.next, wake = ride.wakeAt;
    for (var i = 0; i < at.length; i++) {
      final x = xOf(at[i]);
      if (x < -70 || x > w + 70) continue;
      final passed = (at[i] - a) * dir < -3;
      final isNext = i == next, isWake = i == wake;
      final c = Offset(x, lineY);
      final r = isNext ? 7.5 : 5.5;
      canvas.drawCircle(c, r, Paint()..color = isWake ? brandAmber : (passed ? brandGreen : Colors.white));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isNext ? 3 : 2
          ..color = isWake ? const Color(0xFFB7791F) : (passed || isNext ? brandGreen : const Color(0xFFB4C0BA)),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: names[i],
          style: TextStyle(
            fontSize: isNext ? 12.5 : 11.5,
            fontWeight: isNext ? FontWeight.w800 : FontWeight.w600,
            color: isWake ? const Color(0xFF8A5A00) : (isNext ? _ink : _muted),
            fontFamily: 'Jakarta',
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
        textScaler: scaler.clamp(maxScaleFactor: 1.2),
      )..layout(maxWidth: 104);
      tp.paint(canvas, Offset(x - tp.width / 2, lineY + 13));
    }

    // The train: a short car pointing the way it goes, with a soft pulse.
    final pulse = (math.sin(frame.value * math.pi * 1.25) + 1) / 2;
    final moving = ride.speed >= 3;
    if (moving) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(trainX, lineY), width: 34 + pulse * 10, height: 18 + pulse * 8),
            const Radius.circular(12)),
        Paint()..color = brandGreen.withValues(alpha: 0.18 * (1 - pulse)),
      );
    }
    final body = RRect.fromRectAndCorners(
      Rect.fromCenter(center: Offset(trainX, lineY), width: 30, height: 14),
      topLeft: const Radius.circular(4),
      bottomLeft: const Radius.circular(4),
      topRight: const Radius.circular(8),
      bottomRight: const Radius.circular(8),
    );
    canvas.drawRRect(body.inflate(2), Paint()..color = Colors.white);
    canvas.drawRRect(body, Paint()..color = brandGreen);
    for (var k = 0; k < 3; k++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(trainX - 11 + k * 7.5, lineY - 3.5, 5, 4), const Radius.circular(1.2)),
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }

    // Soft edges, so stations slide in and out instead of popping.
    for (final (x0, x1) in [(0.0, 26.0), (w, w - 26)]) {
      final rect = Rect.fromLTRB(math.min(x0, x1), 0, math.max(x0, x1), s.height);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(colors: [Colors.white, Colors.white.withValues(alpha: 0)])
              .createShader(Rect.fromPoints(Offset(x0, 0), Offset(x1, 0))),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StripPainter old) => true;
}

// ------------------------------------------------------------- alert, stats

class _AlertCard extends StatelessWidget {
  final String? station;
  final VoidCallback onTap;
  final VoidCallback onClear;
  const _AlertCard({required this.station, required this.onTap, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final set = station != null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: set ? const Color(0xFFFFF6E5) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: set ? const Color(0xFFF1D49A) : brandGreen, width: 1.5),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                // The bell rings once when an alarm is set.
                TweenAnimationBuilder<double>(
                  key: ValueKey(station),
                  tween: Tween(begin: set ? 0 : 1, end: 1),
                  duration: const Duration(milliseconds: 900),
                  builder: (_, t, child) => Transform.rotate(
                    angle: math.sin(t * math.pi * 6) * (1 - t) * 0.45,
                    child: child,
                  ),
                  child: Icon(set ? Icons.alarm_on : Icons.notifications_active_outlined,
                      color: set ? const Color(0xFF8A5A00) : brandGreen),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    set ? 'Buzzes before $station. Tap to change.' : 'Buzz me before my stop',
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _ink),
                  ),
                ),
                if (set)
                  IconButton(tooltip: 'Remove the alert', onPressed: onClear, icon: const Icon(Icons.close))
                else
                  const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Get off next": amber, breathing, with a ringing bell, until dismissed.
const _rust = Color(0xFF9A3412);

/// What stops a ride from starting, and the button that fixes it.
class _LocationProblemCard extends StatelessWidget {
  final LocationProblem problem;
  final VoidCallback onFix;
  const _LocationProblemCard({required this.problem, required this.onFix});

  @override
  Widget build(BuildContext context) {
    final (message, action) = locationHelp(problem);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF5D3B3)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.location_off_outlined, color: _rust, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(message, style: const TextStyle(color: _rust, fontSize: 13.5, height: 1.4))),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onFix,
                style: TextButton.styleFrom(foregroundColor: _rust),
                child: Text(action, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Location went off mid-ride: the ride is waiting for it.
class _LocationOffBanner extends StatelessWidget {
  final VoidCallback onTurnOn;
  const _LocationOffBanner({required this.onTurnOn});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(color: brandAmber, borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              const Icon(Icons.location_off, color: _ink, size: 26),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Location is off', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: _ink)),
                    SizedBox(height: 2),
                    Text('The ride is waiting. Turn it back on to keep following the train.',
                        style: TextStyle(fontSize: 13, height: 1.35, color: _ink)),
                  ],
                ),
              ),
              TextButton(
                onPressed: onTurnOn,
                style: TextButton.styleFrom(foregroundColor: _ink),
                child: const Text('Turn on', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WakeBanner extends StatefulWidget {
  final String station;
  final VoidCallback onDone;
  const _WakeBanner({required this.station, required this.onDone});

  @override
  State<_WakeBanner> createState() => _WakeBannerState();
}

class _WakeBannerState extends State<_WakeBanner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = _c.value;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: brandAmber,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: brandAmber.withValues(alpha: 0.45 * (1 - t)),
                  blurRadius: 4 + 18 * t,
                  spreadRadius: 8 * t,
                ),
              ],
            ),
            child: child,
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            children: [
              AnimatedBuilder(
                animation: _c,
                builder: (_, child) => Transform.rotate(
                  angle: _c.value < 0.4 ? math.sin(_c.value / 0.4 * math.pi * 5) * 0.35 : 0,
                  child: child,
                ),
                child: const Icon(Icons.alarm, color: _ink, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('${widget.station} is next. Get ready to get off.',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
              ),
              TextButton(onPressed: widget.onDone, child: const Text('OK')),
            ],
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;
  const _Panel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _mist),
      ),
      child: child,
    );
  }
}

class _Figure extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _Figure({required this.icon, required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: brandGreen),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text(value,
                    key: ValueKey(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
              ),
              Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
            ],
          ),
        ),
      ],
    );
  }
}

/// A figure that eases to each new value instead of jumping.
class _Stat extends StatelessWidget {
  final double? value;
  final String Function(double)? format;
  final String? text;
  final String label;
  const _Stat({required double this.value, required String Function(double) this.format, required this.label})
      : text = null;
  const _Stat.text(String this.text, {required this.label})
      : value = null,
        format = null;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink);
    return Column(
      children: [
        if (text != null)
          Text(text!, style: style)
        else
          TweenAnimationBuilder<double>(
            tween: Tween(end: value),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => Text(format!(v), style: style),
          ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
      ],
    );
  }
}

// ------------------------------------------------------------- the cockpit

/// What the cockpit draws this frame, updated by its ticker.
class _View extends ChangeNotifier {
  double phase = 0; // sleepers, 0..1 between two
  double curve = 0; // -1 (bends left) .. 1 (bends right)
  double glow = 0.25; // rails, dim when idle
  double? along;
  bool south = true;

  void changed() => notifyListeners();
}

/// The view from the front of the train: the deck running to the horizon,
/// rails bending as the real track bends ahead, sleepers rushing past at the
/// train's speed, the next station's platforms rising as it nears, and a
/// speed dial.
class _Cockpit extends StatefulWidget {
  final RideController ride;
  final String status;
  final Color tone;
  final String? gps;
  final bool live;
  const _Cockpit({required this.ride, required this.status, required this.tone, required this.gps, required this.live});

  @override
  State<_Cockpit> createState() => _CockpitState();
}

class _CockpitState extends State<_Cockpit> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _view = _View();
  Duration _last = Duration.zero;

  static const _sleeperGap = 3.0; // metres

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _last = now;
    final r = widget.ride, v = _view;
    final running = r.running;
    final a = running ? r.alongAt(DateTime.now()) : null;
    final south = r.south ?? true;

    // How the track turns over the next 260 m, as a gentle bend.
    var target = 0.0;
    if (a != null && r.south != null) {
      final dir = south ? 1.0 : -1.0;
      final turn = r.track.bearingAt(a + dir * 260, span: 60) - r.track.bearingAt(a, span: 30);
      target = (((turn + math.pi) % (2 * math.pi) - math.pi) / 0.55).clamp(-1.0, 1.0);
    }
    final mps = running ? r.speed / 3.6 * r.pace : 0.0;
    final phase = (v.phase + dt * mps / _sleeperGap) % 1.0;
    final curve = v.curve + (target - v.curve) * math.min(1.0, dt * 1.8);
    final glow = v.glow + ((widget.live ? 1.0 : 0.3) - v.glow) * math.min(1.0, dt * 3);

    // Only repaint when something on screen moves.
    final moved = (phase - v.phase).abs() > 1e-4 ||
        (curve - v.curve).abs() > 1e-4 ||
        (glow - v.glow).abs() > 1e-3 ||
        a != v.along ||
        south != v.south;
    if (!moved) return;
    v
      ..phase = phase
      ..curve = curve
      ..glow = glow
      ..along = a
      ..south = south
      ..changed();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final night = moodAt(DateTime.now()) == SkyMood.night;
    final tone = widget.tone;
    return AspectRatio(
      aspectRatio: 1.12,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: CustomPaint(painter: _CockpitPainter(_view, widget.ride.track, night: night)),
            ),
            Align(
              alignment: const Alignment(0, -0.84),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  _Chip(
                    color: tone,
                    icon: tone == _live
                        ? Icons.gps_fixed
                        : widget.status.startsWith('At ')
                            ? Icons.place
                            : Icons.pause_circle_filled,
                    text: widget.status,
                  ),
                  if (widget.gps != null) _Chip(color: Colors.white70, text: widget.gps!),
                ],
              ),
            ),
            Align(
              alignment: const Alignment(0, 0.42),
              child: SizedBox(
                width: 188,
                height: 188,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: widget.ride.running ? widget.ride.speed : 0),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => CustomPaint(
                    painter: _DialPainter(v / 100),
                    // A dark disc behind the number keeps it clear of the rails.
                    child: Container(
                      margin: const EdgeInsets.all(28),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: 0.5)),
                      alignment: Alignment.center,
                      child: FittedBox(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${v.round()}',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 56, fontWeight: FontWeight.w800, height: 1)),
                            const Text('km/h', style: TextStyle(color: Colors.white70, fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final Color color;
  final IconData? icon;
  final String text;
  const _Chip({required this.color, this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.9)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
          ],
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(text,
                key: ValueKey(text), style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _CockpitPainter extends CustomPainter {
  final _View view;
  final RailTrack track;
  final bool night;
  _CockpitPainter(this.view, this.track, {required this.night}) : super(repaint: view);

  static const _near = 6.0; // metres ahead at the bottom edge

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final horizon = h * 0.38, cx = w / 2;
    final k = w * 0.22 / 0.72; // pixels per metre across, right at the bottom edge
    final v = view;
    // Depth d runs from 1 (the bottom edge) to 0 (the horizon); true
    // perspective puts things at d = near / distance.
    double y(double d) => horizon + d * (h - horizon);
    double x(double d, double across) => cx + across * d * k + v.curve * w * 0.42 * (1 - d) * (1 - d);
    double up(double d, double metres) => metres * d * k;

    // Sky, and a low city at the horizon.
    final sky = Rect.fromLTWH(0, 0, w, horizon);
    canvas.drawRect(
      sky,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: night ? const [Color(0xFF08142F), Color(0xFF1B3570)] : const [Color(0xFF1B5FC6), Color(0xFF8ACBF5)],
        ).createShader(sky),
    );
    final city = Paint()..color = night ? const Color(0xFF0D1C3D) : const Color(0x553A6EA8);
    final lit = Paint()..color = const Color(0xFFFFD66B);
    final rnd = math.Random(4);
    for (var bx = 0.0; bx < w; bx += w * 0.045) {
      final bh = h * (0.02 + rnd.nextDouble() * 0.06);
      canvas.drawRect(Rect.fromLTWH(bx, horizon - bh, w * 0.04, bh), city);
      if (night && rnd.nextBool()) {
        canvas.drawRect(Rect.fromLTWH(bx + w * 0.012, horizon - bh * 0.6, w * 0.008, w * 0.008), lit);
      }
    }
    final ground = Rect.fromLTWH(0, horizon, w, h - horizon);
    canvas.drawRect(
      ground,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: night ? const [Color(0xFF16233F), Color(0xFF0A1222)] : const [Color(0xFF5F7486), Color(0xFF2B3A46)],
        ).createShader(ground),
    );

    // Depths from near to far, closer together far away.
    final depths = [for (var i = 0; i <= 40; i++) math.pow(1 - i / 40, 1.6).toDouble().clamp(0.012, 1.0)];
    Path strip(double a, double b) {
      final p = Path()..moveTo(x(depths.first, a), y(depths.first));
      for (final d in depths.skip(1)) {
        p.lineTo(x(d, a), y(d));
      }
      for (final d in depths.reversed) {
        p.lineTo(x(d, b), y(d));
      }
      return p..close();
    }

    Path line(double across) {
      final p = Path()..moveTo(x(depths.first, across), y(depths.first));
      for (final d in depths.skip(1)) {
        p.lineTo(x(d, across), y(d));
      }
      return p;
    }

    // The deck between its low walls.
    canvas.drawPath(strip(-2.7, 2.7), Paint()..color = const Color(0xFF1F2C36));
    canvas.drawPath(strip(-1.3, 1.3), Paint()..color = const Color(0xFF283845));
    final wall = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0x66FFFFFF);
    canvas.drawPath(line(-2.7), wall);
    canvas.drawPath(line(2.7), wall);

    // Sleepers rushing toward you.
    final sleeper = Paint()..color = const Color(0x55FFFFFF);
    for (var i = 0; i < 70; i++) {
      final z = _near + (i + 1 - v.phase) * _CockpitState._sleeperGap;
      final d = _near / z;
      if (d < 0.02) break;
      canvas.drawLine(Offset(x(d, -1.1), y(d)), Offset(x(d, 1.1), y(d)), sleeper..strokeWidth = 0.6 + d * 5);
    }

    // The rails, glowing brighter while the ride is live.
    for (final r in [-0.72, 0.72]) {
      canvas.drawPath(
        line(r),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round
          ..color = _live.withValues(alpha: 0.22 * v.glow),
      );
      canvas.drawPath(
        line(r),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(const Color(0xFF8FA3B0), _live, v.glow)!,
      );
    }

    // Stations ahead (or alongside): platforms on both sides and a canopy.
    final a = v.along;
    if (a == null) return;
    final dir = v.south ? 1.0 : -1.0;
    final stations = <double>[
      for (final m in track.at)
        if ((m - a) * dir > -95 && (m - a) * dir < 700) (m - a) * dir,
    ]..sort((p, q) => q.compareTo(p)); // far first
    for (final z in stations) {
      final zNear = math.max(_near, z - 90), zFar = z + 90;
      if (zFar <= _near) continue;
      final dn = _near / zNear, df = _near / zFar;
      for (final side in [-1.0, 1.0]) {
        final inner = side * 1.75, outer = side * 7.0;
        // The platform's edge face, then its top.
        final face = Path()
          ..moveTo(x(dn, inner), y(dn))
          ..lineTo(x(df, inner), y(df))
          ..lineTo(x(df, inner), y(df) - up(df, 1.05))
          ..lineTo(x(dn, inner), y(dn) - up(dn, 1.05))
          ..close();
        canvas.drawPath(face, Paint()..color = night ? const Color(0xFF3A4A63) : const Color(0xFF8C9AA6));
        final top = Path()
          ..moveTo(x(dn, inner), y(dn) - up(dn, 1.05))
          ..lineTo(x(df, inner), y(df) - up(df, 1.05))
          ..lineTo(x(df, outer), y(df) - up(df, 1.05))
          ..lineTo(x(dn, outer), y(dn) - up(dn, 1.05))
          ..close();
        canvas.drawPath(top, Paint()..color = night ? const Color(0xFF55677F) : const Color(0xFFDCE3E8));
        // The yellow line along the platform edge.
        canvas.drawLine(
          Offset(x(dn, inner * 1.12), y(dn) - up(dn, 1.06)),
          Offset(x(df, inner * 1.12), y(df) - up(df, 1.06)),
          Paint()
            ..strokeWidth = 1 + dn * 3
            ..color = const Color(0xFFF2C94C),
        );
        // The canopy overhead.
        final roof = Path()
          ..moveTo(x(dn, inner * 1.05), y(dn) - up(dn, 5.2))
          ..lineTo(x(df, inner * 1.05), y(df) - up(df, 5.2))
          ..lineTo(x(df, outer), y(df) - up(df, 5.6))
          ..lineTo(x(dn, outer), y(dn) - up(dn, 5.6))
          ..close();
        canvas.drawPath(
            roof, Paint()..color = (night ? const Color(0xFF7D8FA8) : Colors.white).withValues(alpha: 0.88));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CockpitPainter old) => old.night != night || old.view != view;
}

class _DialPainter extends CustomPainter {
  final double fraction;
  const _DialPainter(this.fraction);

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final radius = s.shortestSide / 2 - 8;
    final r = Rect.fromCircle(center: c, radius: radius);
    const start = math.pi * 0.75, sweep = math.pi * 1.5;
    final f = fraction.clamp(0.0, 1.0);
    canvas.drawArc(
        r,
        start,
        sweep,
        false,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..strokeCap = StrokeCap.round);
    // A tick every 10 km/h, longer every 50.
    for (var i = 0; i <= 10; i++) {
      final ang = start + sweep * i / 10;
      final major = i % 5 == 0;
      final o = Offset(math.cos(ang), math.sin(ang));
      canvas.drawLine(
        c + o * (radius - 9),
        c + o * (radius - (major ? 17 : 13)),
        Paint()
          ..strokeWidth = major ? 2.2 : 1.4
          ..color = Colors.white.withValues(alpha: i / 10 <= f ? 0.85 : 0.35),
      );
    }
    if (f <= 0) return;
    canvas.drawArc(
        r,
        start,
        sweep * f,
        false,
        Paint()
          ..shader = const SweepGradient(
            colors: [_live, brandAmber],
            startAngle: math.pi * 0.75,
            endAngle: math.pi * 2.25,
          ).createShader(r)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..strokeCap = StrokeCap.round);
    // A bright tip where the arc ends.
    final tip = c + Offset(math.cos(start + sweep * f), math.sin(start + sweep * f)) * radius;
    canvas.drawCircle(tip, 9, Paint()..color = Colors.white.withValues(alpha: 0.25));
    canvas.drawCircle(tip, 4.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _DialPainter old) => old.fraction != fraction;
}
