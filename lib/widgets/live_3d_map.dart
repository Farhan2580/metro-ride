// Live's 3D map, drawn by a web page (assets/live3d, built
// from live3d/) in a WebView: MapLibre GL JS for the city, three.js for the
// line, stations and trains. The app serves the page itself on 127.0.0.1 so
// the map engine runs as it would on a website, and sends it the track, the
// stations and the timetable.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../services/alert_book.dart';
import '../services/live_3d_data.dart';

/// LiveScreen's map builder.
Widget live3dMap(int station, bool follow, bool sound) => Live3DMap(station: station, follow: follow, sound: sound);

class Live3DMap extends StatefulWidget {
  final int station;
  final bool follow;

  /// Whether the trains are heard (the speaker button, and the phone's ringer).
  final bool sound;
  const Live3DMap({super.key, required this.station, required this.follow, this.sound = false});

  @override
  State<Live3DMap> createState() => _Live3DMapState();
}

class _Live3DMapState extends State<Live3DMap> with WidgetsBindingObserver {
  late final WebViewController _web;
  Timer? _clock;
  bool _loaded = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFE6EBE8))
      ..addJavaScriptChannel('Sathi', onMessageReceived: _onMessage);
    // The trains are heard as soon as the map opens, without a tap first.
    final android = _web.platform;
    if (android is AndroidWebViewController) android.setMediaPlaybackRequiresUserGesture(false);
    LivePageServer.start().then((uri) {
      if (mounted) _web.loadRequest(uri);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _run('Live.sound(false)');
    super.dispose();
  }

  bool get _closed => AlertBook.instance.closureAt(DateTime.now()) != null;

  void _run(String js) {
    if (_loaded) _web.runJavaScript(js).catchError((Object _) {});
  }

  void _onMessage(JavaScriptMessage m) {
    final msg = jsonDecode(m.message) as Map<String, dynamic>;
    switch (msg['type']) {
      case 'loaded':
        _loaded = true;
        final data = live3dInit(
          station: widget.station,
          follow: widget.follow,
          now: DateTime.now(),
          closed: _closed,
          reducedMotion: MediaQuery.of(context).disableAnimations,
          debug: false,
        );
        _run('Live.init(${jsonEncode({...data, 'sound': widget.sound})})');
        // Keep the page's clock and today's timetable fresh.
        _clock?.cancel();
        _clock = Timer.periodic(const Duration(seconds: 30), (_) {
          _run('Live.clock(${jsonEncode(live3dClock(DateTime.now(), closed: _closed))})');
        });
      case 'ready':
        if (mounted) setState(() => _ready = true);
      case 'fps':
        debugPrint('live3d: ${msg['fps']} fps, ${msg['trains']} trains');
      case 'error':
        debugPrint('live3d error: ${msg['msg']}');
    }
  }

  @override
  void didUpdateWidget(Live3DMap old) {
    super.didUpdateWidget(old);
    if (old.station != widget.station) _run('Live.setStation(${widget.station})');
    if (old.sound != widget.sound) _run('Live.sound(${widget.sound})');
    if (old.follow != widget.follow) _run('Live.setFollow(${widget.follow})');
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
        WebViewWidget(
          controller: _web,
          gestureRecognizers: const {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
        ),
        IgnorePointer(
          ignoring: _ready,
          child: AnimatedOpacity(
            opacity: _ready ? 0 : 1,
            duration: const Duration(milliseconds: 500),
            child: const ColoredBox(
              color: Color(0xFFE6EBE8),
              child: Center(
                child: Text('Loading the 3D line…', style: TextStyle(color: Color(0xFF4A5752), fontSize: 14)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Serves assets/live3d on 127.0.0.1, for this phone only.
class LivePageServer {
  static Future<Uri>? _started;
  static Future<Uri> start() => _started ??= _serve();

  static const _types = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'css': 'text/css; charset=utf-8',
    'json': 'application/json',
    'txt': 'text/plain; charset=utf-8',
  };

  static Future<Uri> _serve() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      var path = req.uri.path;
      if (path == '/' || path.isEmpty) path = '/index.html';
      try {
        if (path.contains('..')) throw const FormatException('bad path');
        final data = await rootBundle.load('assets/live3d$path');
        req.response.headers.contentType = ContentType.parse(_types[path.split('.').last] ?? 'application/octet-stream');
        req.response.headers.set('Cache-Control', 'no-cache');
        req.response.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      } catch (_) {
        req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    });
    return Uri.parse('http://127.0.0.1:${server.port}/index.html');
  }
}
