import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:metro_sathi/screens/ride_screen.dart';
import 'package:metro_sathi/services/location_gate.dart';
import 'package:metro_sathi/services/ride.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final track = RailTrack();

  late RideController ride;
  late StreamController<Fix> fixes;
  late DateTime now;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    now = DateTime(2026, 12, 13, 9);
    ride = RideController(keepAwake: (_) async {}, onWake: (_) {}, clock: () => now);
    fixes = StreamController<Fix>();
  });

  tearDown(() async {
    await ride.stop();
    // Not awaited: a stream nobody listened to never finishes closing.
    unawaited(fixes.close());
  });

  LocationGate stuck(LocationProblem p) => LocationGate(
        isOn: () async => p != LocationProblem.off,
        turnOn: () async => false,
        check: () async => p == LocationProblem.deniedForever
            ? LocationPermission.deniedForever
            : p == LocationProblem.denied
                ? LocationPermission.denied
                : LocationPermission.whileInUse,
        request: () async => p == LocationProblem.denied ? LocationPermission.denied : LocationPermission.whileInUse,
        isPrecise: () async => p != LocationProblem.approximate,
        openSettings: () async => true,
      );

  Future<void> phone(WidgetTester tester, {double text = 1, LocationGate? gate}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: RideScreen(controller: ride, gate: gate),
    ));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> at(WidgetTester tester, double along, {double kmh = 60, double accuracy = 8}) async {
    now = now.add(const Duration(seconds: 5));
    final p = track.pointAt(along);
    fixes.add(Fix(p.$1, p.$2, kmh / 3.6, accuracy: accuracy, time: now));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('before a ride: start or simulate, with the map data credited', (tester) async {
    await phone(tester);
    expect(find.text('Start ride'), findsOneWidget);
    expect(find.text('Simulate a ride'), findsOneWidget);
    // The note is at the foot of the page.
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    expect(find.textContaining('Wikipedia'), findsNothing);
  });

  testWidgets('a running ride shows the next stop, which way, and where on the line', (tester) async {
    await phone(tester);
    ride.startWith(fixes.stream);
    await at(tester, track.at[8] + 50);
    await at(tester, track.at[8] + 200);
    expect(find.text('Bijoy Sarani'), findsOneWidget);
    expect(find.text('Towards Motijheel'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Between Agargaon and Bijoy Sarani')), findsOneWidget);
    expect(find.textContaining('to go'), findsWidgets);
  });

  testWidgets('a weak GPS reading is shown in the cockpit', (tester) async {
    await phone(tester);
    ride.startWith(fixes.stream);
    await at(tester, track.at[8] + 50);
    await at(tester, track.at[8] + 900, accuracy: 160);
    expect(find.text('Weak GPS signal'), findsOneWidget);
  });

  testWidgets('standing at a station says so', (tester) async {
    await phone(tester);
    ride.startWith(fixes.stream);
    await at(tester, track.at[10], kmh: 0);
    await at(tester, track.at[10], kmh: 0);
    expect(find.text('At Farmgate'), findsOneWidget);
  });

  testWidgets('moving off from a station says the train is leaving it', (tester) async {
    await phone(tester);
    ride.startWith(fixes.stream);
    await at(tester, track.at[10], kmh: 0);
    await at(tester, track.at[10], kmh: 0);
    await at(tester, track.at[10] + 80, kmh: 20);
    expect(find.text('Leaving Farmgate'), findsOneWidget);
  });

  for (final (p, says, fix) in [
    (LocationProblem.off, 'Location is off', 'Turn on location'),
    (LocationProblem.denied, 'needs your location', 'Allow location'),
    (LocationProblem.deniedForever, 'blocked', 'Open settings'),
    (LocationProblem.approximate, 'precise', 'Open settings'),
  ]) {
    testWidgets('Start ride with location ${p.name}: says so, with the fix', (tester) async {
      await phone(tester, gate: stuck(p));
      await tester.tap(find.text('Start ride'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining(says), findsOneWidget);
      expect(find.text(fix), findsOneWidget);
      expect(ride.running, isFalse);
    });
  }

  testWidgets('location switched off mid-ride shows a banner to turn it back on', (tester) async {
    await phone(tester, gate: stuck(LocationProblem.off));
    ride.startWith(fixes.stream);
    final status = StreamController<bool>();
    ride.watchLocation(status.stream, () => const Stream<Fix>.empty());
    await at(tester, track.at[8] + 50);
    status.add(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Location is off'), findsWidgets);
    expect(find.text('Turn on'), findsOneWidget);
    unawaited(status.close());
  });

  testWidgets('fits a phone with large text, before and during a ride', (tester) async {
    await phone(tester, text: 1.3);
    expect(tester.takeException(), isNull);
    ride.startWith(fixes.stream);
    await at(tester, stationCoords.isEmpty ? 0 : track.at[8] + 50);
    await at(tester, track.at[8] + 200);
    expect(tester.takeException(), isNull);
  });
}
