import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/sounds.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final sounds = Sounds.instance;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(Sounds.channel, (call) async {
      calls.add(call);
      return call.method == 'silent' ? false : null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(Sounds.channel, null));

  Future<void> phoneSays(bool silent) => messenger.handlePlatformMessage(
        Sounds.channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall('silentChanged', silent)),
        (_) {},
      );

  test('a sound plays by its file name', () async {
    await sounds.play(Sound.cardRead);
    await sounds.play(Sound.cardError);
    await sounds.play(Sound.alarm);
    expect(calls.map((c) => c.method), ['play', 'play', 'play']);
    expect(calls.map((c) => c.arguments), [
      {'name': 'card_read'},
      {'name': 'card_error'},
      {'name': 'alarm'},
    ]);
  });

  test('with no sound player nothing breaks', () async {
    messenger.setMockMethodCallHandler(Sounds.channel, null);
    await sounds.play(Sound.landed);
  });

  test('on load it asks whether the phone is on silent', () async {
    messenger.setMockMethodCallHandler(Sounds.channel, (call) async => call.method == 'silent' ? true : null);
    await sounds.load();
    expect(sounds.silent.value, isTrue);
  });

  test('the phone going silent, and back, is heard at once', () async {
    await sounds.load();
    await phoneSays(true);
    expect(sounds.silent.value, isTrue);
    expect(sounds.liveHeard, isFalse);
    await phoneSays(false);
    expect(sounds.silent.value, isFalse);
    expect(sounds.liveHeard, isTrue);
  });

  test('train sounds on Live are on until turned off, and that is remembered', () async {
    await sounds.load();
    expect(sounds.liveOn.value, isTrue);
    await sounds.setLiveOn(false);
    expect(sounds.liveOn.value, isFalse);
    expect(sounds.liveHeard, isFalse);
    sounds.liveOn.value = true; // as if the app had started again
    await sounds.load();
    expect(sounds.liveOn.value, isFalse);
  });
}
