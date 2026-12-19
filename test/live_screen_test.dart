import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/screens/live_screen.dart';
import 'package:metro_sathi/services/alert_book.dart';
import 'package:metro_sathi/services/service_alerts.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/sounds.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

/// Stands in for the real map, which needs the phone.
Widget fakeMap(int station, bool follow, bool sound) =>
    Column(children: [Text('map at $station'), Text(sound ? 'trains heard' : 'trains quiet')]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> phone(WidgetTester tester, Widget app) async {
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    await AppStore.instance.addReading(sampleReading());
    Sounds.instance.silent.value = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Sounds.channel, (call) async => call.method == 'silent' ? false : null);
    await Sounds.instance.load();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app);
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('opens on the 3D map at the station of your last trip, labelled as an estimate', (tester) async {
    await phone(tester, const MaterialApp(home: LiveScreen(map: fakeMap)));
    expect(find.text('map at 3'), findsOneWidget); // Pallabi
    expect(find.textContaining('Pallabi', findRichText: true), findsWidgets);
    expect(find.textContaining('Estimated from the timetable'), findsOneWidget);
    expect(find.text('Uttara Center'), findsNothing); // the line diagram waits behind the switch
  });

  testWidgets('"Line" switches to the whole line, and back', (tester) async {
    await phone(tester, const MaterialApp(home: LiveScreen(map: fakeMap)));
    // The views cross-fade; the old one leaves on the frame after the fade.
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    await tester.tap(find.text('Line'));
    await settle();
    expect(find.text('Uttara Center'), findsOneWidget);
    expect(find.text('map at 3'), findsNothing);
    await tester.tap(find.text('3D map'));
    await settle();
    expect(find.text('map at 3'), findsOneWidget);
    expect(find.text('Uttara Center'), findsNothing);
  });

  group('train sounds', () {
    testWidgets('the map plays the trains unless told not to', (tester) async {
      await phone(tester, const MaterialApp(home: LiveScreen(map: fakeMap)));
      expect(find.text('trains heard'), findsOneWidget);
      expect(find.byTooltip('Mute train sounds'), findsOneWidget);
    });

    testWidgets('the speaker button mutes them, and unmutes them, and it is remembered', (tester) async {
      await phone(tester, const MaterialApp(home: LiveScreen(map: fakeMap)));
      await tester.tap(find.byTooltip('Mute train sounds'));
      await tester.pump();
      expect(find.text('trains quiet'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool('live_sound'), isFalse);
      await tester.tap(find.byTooltip('Play train sounds'));
      await tester.pump();
      expect(find.text('trains heard'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool('live_sound'), isTrue);
    });

    testWidgets('a phone on silent keeps them quiet at once, and the button says why', (tester) async {
      await phone(tester, const MaterialApp(home: LiveScreen(map: fakeMap)));
      Sounds.instance.silent.value = true;
      await tester.pump();
      expect(find.text('trains quiet'), findsOneWidget);
      await tester.tap(find.byTooltip('Phone on silent'));
      await tester.pump();
      expect(find.text('Your phone is on silent. Turn its sound on to hear the trains.'), findsOneWidget);
      expect(Sounds.instance.liveOn.value, isTrue);
      Sounds.instance.silent.value = false;
      await tester.pump();
      expect(find.text('trains heard'), findsOneWidget);
    });
  });

  testWidgets('no map is built while the Live tab is hidden', (tester) async {
    await phone(tester, const TickerMode(enabled: false, child: MaterialApp(home: LiveScreen(map: fakeMap))));
    expect(find.textContaining('map at'), findsNothing);
  });

  testWidgets('the 3D view fits a phone with large text', (tester) async {
    await phone(
      tester,
      MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
        home: const LiveScreen(map: fakeMap),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget); // follow a train
  });

  group('metro service alerts', () {
    final monday10 = DateTime(2027, 3, 8, 10); // trains run every 10 minutes then
    final book = AlertBook.instance;
    Finder trainMarkers() =>
        find.byWidgetPredicate((w) => w is AnimatedPositioned && w.key is ValueKey<String>, skipOffstage: false);

    Future<void> withAlert(Map<String, String>? data, {String title = 'No metro today'}) async {
      SharedPreferences.setMockInitialValues({});
      await book.load(now: monday10);
      if (data != null) {
        await book.add(ServiceAlert.fromPush(id: 'a', title: title, data: data, sentAt: monday10), now: monday10);
      }
    }

    Future<void> showLine(WidgetTester tester) async {
      await tester.tap(find.text('Line'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    testWidgets('on an ordinary Monday morning the line has trains', (tester) async {
      await withAlert(null);
      await phone(tester, MaterialApp(home: LiveScreen(map: fakeMap, clock: () => monday10)));
      await showLine(tester);
      expect(trainMarkers(), findsWidgets);
    });

    testWidgets('while the metro is closed, Live shows no trains and says why', (tester) async {
      await withAlert({'kind': 'closed', 'back': 'Tuesday 6:40 am'});
      await phone(tester, MaterialApp(home: LiveScreen(map: fakeMap, clock: () => monday10)));
      expect(find.text('No trains now: No metro today'), findsOneWidget);
      expect(find.textContaining('Trains back Tuesday 6:40 am.'), findsOneWidget);
      final follow = tester.widget<ButtonStyleButton>(
          find.ancestor(of: find.text('Follow a train'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      expect(follow.onPressed, isNull);
      await showLine(tester);
      expect(trainMarkers(), findsNothing);
    });

    testWidgets('closed stations are named, and trains still run', (tester) async {
      await withAlert({'kind': 'stations', 'stations': 'Farmgate, Mirpur 10'}, title: 'Two stations closed');
      await phone(tester, MaterialApp(home: LiveScreen(map: fakeMap, clock: () => monday10)));
      expect(find.text('Mirpur 10, Farmgate closed: trains pass without stopping'), findsOneWidget); // line order, north to south
      await showLine(tester);
      expect(trainMarkers(), findsWidgets);
    });
  });
}
