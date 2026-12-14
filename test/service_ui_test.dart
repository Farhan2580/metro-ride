import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:metro_sathi/main.dart';
import 'package:metro_sathi/screens/notices_screen.dart';
import 'package:metro_sathi/services/alert_book.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/service_alerts.dart';
import 'package:metro_sathi/services/service_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime dhaka(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 6));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mon = dhaka(2027, 3, 8, 10);
  final book = AlertBook.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await AppStore.instance.load();
    book.clock = () => mon;
    await book.load();
    ServicePush.allowed.value = null;
  });

  tearDown(() => book.clock = DateTime.now);

  Future<void> add(String id, String title, Map<String, String> data, {String body = ''}) =>
      book.add(ServiceAlert.fromPush(id: id, title: title, body: body, data: data, sentAt: mon));

  Future<void> phone(WidgetTester tester, Widget app, {double text = 1}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view).copyWith(textScaler: TextScaler.linear(text)),
      child: app,
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Widget notices() => const MaterialApp(home: Scaffold(body: NoticesScreen()));

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('a closure today shows on Home, and tapping it opens Notices', (tester) async {
    await add('eid', 'No metro today', {'kind': 'closed'}, body: 'Eid-ul-Fitr');
    await phone(tester, const MetroSathiApp());
    expect(find.text('No metro today'), findsOneWidget);
    await tester.tap(find.text('No metro today'));
    await settle(tester);
    expect(find.text('Metro service'), findsOneWidget);
  });

  testWidgets('a metro alert tapped while Notices is open does not open a second Notices', (tester) async {
    await phone(tester, const MetroSathiApp());
    final context = tester.element(find.byType(MainShell));
    NoticesScreen.open(context);
    await settle(tester);
    NoticesScreen.open(context); // the alert's notification tapped now
    await settle(tester);
    expect(find.byType(NoticesScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(NoticesScreen), findsNothing);
    NoticesScreen.open(context); // and once closed, it opens again
    await settle(tester);
    expect(find.byType(NoticesScreen), findsOneWidget);
  });

  testWidgets('Notices lists the alert under Metro service, above the card notices', (tester) async {
    await add('eid', 'No metro today', {'kind': 'closed'}, body: 'Eid-ul-Fitr');
    await phone(tester, notices());
    expect(find.text('Today, all day'), findsNothing); // sent at 10 am: today until the night
    expect(find.text('Today from 10:00 am'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Metro service')).dy,
        lessThan(tester.getTopLeft(find.text('No metro today')).dy));
    expect(tester.getTopLeft(find.text('No metro today')).dy,
        lessThan(tester.getTopLeft(find.text('Online recharge needs one AVM tap')).dy));
  });

  testWidgets('with no alerts, Notices says the trains run as usual, with times', (tester) async {
    await phone(tester, notices());
    expect(find.text('Trains are running as usual today'), findsOneWidget);
    expect(find.text('First train 6:30 am, last 10:30 pm'), findsOneWidget);
  });

  testWidgets('Friday morning: no trains until about 3 pm, on Home and in Notices', (tester) async {
    book.clock = () => dhaka(2027, 3, 12, 10);
    await phone(tester, const MetroSathiApp());
    expect(find.text('No trains until about 3 pm (Friday)'), findsOneWidget);
    await phone(tester, notices());
    expect(find.text('No trains until about 3 pm (Friday)'), findsOneWidget);
  });

  testWidgets('the bell shows a dot for a new alert, gone once Notices has been opened', (tester) async {
    await phone(tester, const MetroSathiApp());
    Badge bell() => tester.widget<Badge>(find.descendant(of: find.byTooltip('Notices'), matching: find.byType(Badge)));
    expect(bell().isLabelVisible, isFalse);
    await add('m1', 'Farmgate closed', {'kind': 'stations', 'stations': 'Farmgate'});
    await tester.pump();
    expect(bell().isLabelVisible, isTrue);
    await tester.tap(find.byTooltip('Notices'));
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    expect(bell().isLabelVisible, isFalse);
  });

  testWidgets('three long alerts fit a phone with large text', (tester) async {
    for (var i = 0; i < 3; i++) {
      await add('long$i', 'Metro service is suspended between Agargaon and Motijheel for repairs ($i)',
          {'kind': 'delay', 'until': '2027-03-10 18:30', 'back': 'Wednesday evening, after the repairs'},
          body: 'Trains run only between Uttara North and Agargaon. Take a bus from Agargaon to continue south.');
    }
    await phone(tester, const MetroSathiApp(), text: 1.3);
    expect(tester.takeException(), isNull);
    await phone(tester, notices(), text: 1.3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Metro alerts switch turns the alerts off', (tester) async {
    await phone(tester, notices());
    expect(book.enabled, isTrue);
    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(book.enabled, isFalse);
  });

  testWidgets('with notifications refused in settings, Notices says how to turn them on', (tester) async {
    ServicePush.allowed.value = false;
    await phone(tester, notices());
    expect(find.text('Open settings'), findsOneWidget);
  });
}
