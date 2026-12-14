// Ride's cockpit as the view from the driver's seat, drawn
// by the 3D Live page in cab mode (assets/live3d, source in live3d/) and
// moved by the ride: the phone's GPS, or the simulated trip. The page eases
// the train between GPS readings and, at each stop, works out which car the
// phone rides in, so the cab stands where the train's front really is.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../data/stations.dart';
import '../services/alert_book.dart';
import '../services/live_3d_data.dart';
import '../services/ride.dart';
import 'live_3d_map.dart' show LivePageServer;

/// RideScreen's cockpit builder.
Widget rideCab(RideController ride, String status, Color tone, String? gps, bool live) =>
    _CabFrame(ride: ride, status: status, tone: tone, gps: gps);

/// Where [along] metres lies in stations from Uttara North (2.5 is halfway
/// between the third and the fourth), so the page can put it on its own
/// drawing of the track.
double stationsAlong(List<double> at, double along) {
  var k = 0;
  while (k < at.length - 2 && along > at[k + 1]) {
    k++;
  }
  return k + (along - at[k]) / (at[k + 1] - at[k]);
}

const _glass = Color(0xFF0E1214);

/// The windscreen: the 3D view behind a dark frame, a dashboard along the
/// bottom with the speed and the next stop, and the ride's state on top.
class _CabFrame extends StatelessWidget {
  final RideController ride;
  final String status;
  final Color tone;
  final String? gps;
  const _CabFrame({required this.ride, required this.status, required this.tone, required this.gps});

  @override
  Widget build(BuildContext context) {
    // A platform view: only while this tab shows, and never in widget tests,
    // which have no web view.
    final visible = TickerMode.valuesOf(context).enabled && !Platform.environment.containsKey('FLUTTER_TEST');
    // After a ride ends its last place lingers; the dashboard goes blank.
    final on = ride.running;
    final next = on ? ride.next : null;
    final dist = on ? ride.distanceToNext : null;
    final names = openStations.map((s) => s.name).toList();
    final stopped = on ? ride.stoppedAt : null;
    return AspectRatio(
      aspectRatio: 0.9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          fit: StackFit.expand,
          children: [
            visible ? _Cab3D(ride: ride) : const ColoredBox(color: _glass),
            const IgnorePointer(child: CustomPaint(painter: _Windscreen())),
            Align(
              alignment: const Alignment(0, -0.9),
              child: IgnorePointer(
                child: Wrap(
                  spacing: 6,
                  children: [
                    _CabChip(text: status, color: tone),
                    if (gps != null) _CabChip(text: gps!, color: Colors.white70),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 10,
              child: IgnorePointer(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: ride.running ? ride.speed : 0),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${v.round()}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 44,
                              fontWeight: FontWeight.w800,
                              height: 1,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Text('km/h', style: TextStyle(color: Colors.white70, fontSize: 13)),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          stopped != null ? 'At' : 'Next',
                          style: const TextStyle(color: Colors.white60, fontSize: 11.5, height: 1.1),
                        ),
                        Text(
                          stopped != null
                              ? names[stopped]
                              : next == null
                                  ? '—'
                                  : names[next],
                          style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w700, height: 1.2),
                        ),
                        if (stopped == null && dist != null)
                          Text(
                            dist >= 1000 ? '${(dist / 1000).toStringAsFixed(1)} km' : '${(dist / 10).round() * 10} m',
                            style: const TextStyle(color: Color(0xFF7FE8C2), fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CabChip extends StatelessWidget {
  final String text;
  final Color color;
  const _CabChip({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.85)),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w700)),
    );
  }
}

/// The cab round the glass: a dark frame with soft corners, thicker at the
/// bottom where the dashboard is, and the glass's faint tint at its edges.
class _Windscreen extends CustomPainter {
  const _Windscreen();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final dash = h * 0.23;
    final glass = RRect.fromLTRBAndCorners(
      10,
      10,
      w - 10,
      h - dash,
      topLeft: const Radius.circular(34),
      topRight: const Radius.circular(34),
      bottomLeft: const Radius.circular(18),
      bottomRight: const Radius.circular(18),
    );
    final frame = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(glass);
    canvas.drawPath(frame, Paint()..color = _glass);
    // The dashboard's top edge catches a little light.
    canvas.drawLine(
      Offset(28, h - dash + 0.5),
      Offset(w - 28, h - dash + 0.5),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..strokeWidth = 1,
    );
    // Tinted glass, darker towards its edges.
    canvas.save();
    canvas.clipRRect(glass);
    canvas.drawRect(
      glass.outerRect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.9,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.28)],
          stops: const [0.62, 1],
        ).createShader(glass.outerRect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Windscreen old) => false;
}

/// The page in cab mode, fed the ride.
class _Cab3D extends StatefulWidget {
  final RideController ride;
  const _Cab3D({required this.ride});

  @override
  State<_Cab3D> createState() => _Cab3DState();
}

class _Cab3DState extends State<_Cab3D> with WidgetsBindingObserver {
  late final WebViewController _web;
  Timer? _clock;
  bool _loaded = false;
  bool _ready = false;
  String? _sent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.ride.addListener(_push);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(_glass)
      ..addJavaScriptChannel('Sathi', onMessageReceived: _onMessage);
    LivePageServer.start().then((uri) {
      if (mounted) _web.loadRequest(uri);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ride.removeListener(_push);
    _clock?.cancel();
    super.dispose();
  }

  bool get _closed => AlertBook.instance.closureAt(DateTime.now()) != null;

  void _run(String js) {
    if (_loaded) _web.runJavaScript(js).catchError((Object _) {});
  }

  /// Tells the page where the ride is, whenever that changes.
  void _push() {
    final r = widget.ride, a = r.along;
    final Map<String, Object?> m;
    if (!r.running || a == null || !r.onLine) {
      m = {'p': null, 'id': null};
    } else {
      final at = r.track.at;
      final p = stationsAlong(at, a);
      final k = p.floor().clamp(0, at.length - 2);
      m = {
        'p': p,
        'v': r.speed / 3.6 / (at[k + 1] - at[k]), // stations a second
        'pace': r.pace,
        'south': r.south,
        'id': r.started?.millisecondsSinceEpoch,
      };
    }
    final js = 'Live.ride(${jsonEncode(m)})';
    if (js == _sent) return;
    _sent = js;
    _run(js);
  }

  void _onMessage(JavaScriptMessage m) {
    final msg = jsonDecode(m.message) as Map<String, dynamic>;
    switch (msg['type']) {
      case 'loaded':
        _loaded = true;
        final data = {
          ...live3dInit(
            station: 0,
            follow: false,
            now: DateTime.now(),
            closed: _closed,
            reducedMotion: MediaQuery.of(context).disableAnimations,
          ),
          'cab': true,
        };
        _run('Live.init(${jsonEncode(data)})');
        _sent = null;
        _push();
        _clock?.cancel();
        _clock = Timer.periodic(const Duration(seconds: 30), (_) {
          _run('Live.clock(${jsonEncode(live3dClock(DateTime.now(), closed: _closed))})');
        });
      case 'ready':
        if (mounted) setState(() => _ready = true);
      case 'fps':
        debugPrint('cab3d: ${msg['fps']} fps');
      case 'error':
        debugPrint('cab3d error: ${msg['msg']}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _run('Live.pause(${s != AppLifecycleState.resumed})');
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        WebViewWidget(controller: _web),
        IgnorePointer(
          ignoring: _ready,
          child: AnimatedOpacity(
            opacity: _ready ? 0 : 1,
            duration: const Duration(milliseconds: 500),
            child: const ColoredBox(
              color: _glass,
              child: Center(
                child: Text('Loading the cab view…', style: TextStyle(color: Colors.white60, fontSize: 14)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
