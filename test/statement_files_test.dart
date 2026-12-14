import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/statement_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void mock(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(StatementFiles.channel, handler);
  }

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(StatementFiles.channel, null));

  test('saves and returns the file address', () async {
    MethodCall? seen;
    mock((call) async {
      seen = call;
      return 'content://media/external/downloads/42';
    });
    final uri = await StatementFiles.saveToDownloads('Metro statement 2026-12-06.pdf', Uint8List.fromList([1, 2, 3]));
    expect(uri, 'content://media/external/downloads/42');
    expect(seen!.method, 'saveToDownloads');
    expect(seen!.arguments['name'], 'Metro statement 2026-12-06.pdf');
    expect(seen!.arguments['bytes'], [1, 2, 3]);
  });

  test('old Android gets a clear message', () async {
    mock((call) async => throw PlatformException(code: 'unsupported', message: 'Saving needs Android 10 or newer'));
    expect(
      () => StatementFiles.saveToDownloads('a.pdf', Uint8List(1)),
      throwsA(isA<StatementSaveException>()
          .having((e) => e.message, 'message', 'Saving needs Android 10 or newer. Use Share instead.')),
    );
  });

  test('other failures suggest Share', () async {
    mock((call) async => throw PlatformException(code: 'save_failed', message: 'disk full'));
    expect(
      () => StatementFiles.saveToDownloads('a.pdf', Uint8List(1)),
      throwsA(isA<StatementSaveException>()
          .having((e) => e.message, 'message', 'Could not save the PDF (disk full). Use Share instead.')),
    );
  });

  test('open reports when no viewer exists', () async {
    mock((call) async => false);
    expect(await StatementFiles.openPdf('content://x'), isFalse);
  });

  test('a backup is saved as JSON', () async {
    MethodCall? seen;
    mock((call) async {
      seen = call;
      return 'content://media/external/downloads/43';
    });
    await StatementFiles.saveToDownloads('Dhaka Metro Ride backup 2026-12-13.json', Uint8List.fromList([123, 125]),
        mime: 'application/json');
    expect(seen!.arguments['mime'], 'application/json');
  });

  test('picking a file returns its text, or null when cancelled', () async {
    mock((call) async => call.method == 'pickTextFile' ? '{"app":"metro_sathi"}' : null);
    expect(await StatementFiles.pickTextFile(), '{"app":"metro_sathi"}');
    mock((call) async => null);
    expect(await StatementFiles.pickTextFile(), isNull);
  });
}
