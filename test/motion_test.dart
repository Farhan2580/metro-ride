import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/widgets/motion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Haptics go to the platform; answer them so the test has no plugin.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });

  // A fade the compositor runs: the child isn't rebuilt on every frame.
  double opacityOf(WidgetTester tester) => tester
      .widget<FadeTransition>(find.descendant(of: find.byType(Reveal), matching: find.byType(FadeTransition)))
      .opacity
      .value;

  testWidgets('Reveal rises in, then shows its child fully', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Reveal(once: 'test-a', order: 0, child: Text('hello'))));
    expect(opacityOf(tester), 0);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(opacityOf(tester), 1);
  });

  testWidgets('a Reveal that already played starts fully visible', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Reveal(once: 'test-a', order: 0, child: Text('again'))));
    expect(opacityOf(tester), 1);
  });

  testWidgets('reduced motion shows everything at once', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Reveal(once: 'test-b', order: 3, child: Text('calm')),
      ),
    ));
    expect(opacityOf(tester), 1);
  });

  testWidgets('Pressable sinks under the finger and springs back', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: Pressable(child: SizedBox(width: 80, height: 80)))));
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    expect(scale(), 1);
    final g = await tester.startGesture(tester.getCenter(find.byType(Pressable)));
    await tester.pump();
    expect(scale(), 0.95);
    await g.up();
    await tester.pump();
    expect(scale(), 1);
  });

  testWidgets('CountUp waits for its tab to show, then counts to the end', (tester) async {
    Widget app({required bool shown}) => MaterialApp(
          home: TickerMode(
            enabled: shown,
            child: CountUp(once: 'test-count', builder: (_, t) => Text('t=${t.toStringAsFixed(1)}')),
          ),
        );
    await tester.pumpWidget(app(shown: false));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('t=0.0'), findsOneWidget); // still waiting while hidden
    await tester.pumpWidget(app(shown: true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('t=0.0'), findsNothing);
    expect(find.text('t=1.0'), findsNothing); // part way
    await tester.pumpAndSettle();
    expect(find.text('t=1.0'), findsOneWidget);
  });

  testWidgets('a CountUp that already played shows the end at once', (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: CountUp(once: 'test-count', builder: (_, t) => Text('t=${t.toStringAsFixed(1)}'))));
    expect(find.text('t=1.0'), findsOneWidget);
  });
}
