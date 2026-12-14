// The app is called Dhaka Metro Ride everywhere a rider can see it: the
// phone's app list, the app itself, its notifications, PDFs and backups.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();

  test('under its icon the phone shows "Metro Ride", which fits there', () {
    final label = RegExp(r'<application\b[^>]*android:label="([^"]+)"').firstMatch(manifest)?.group(1);
    expect(label, 'Metro Ride');
  });

  test('the app has its own ID, not the template\'s', () {
    expect(gradle, contains('applicationId = "com.dhakametroride.app"'));
    expect(gradle, isNot(contains('applicationId = "com.example')));
  });

  test('a release is signed with the app\'s own key when the key is on this computer', () {
    expect(gradle, contains('key.properties'));
    expect(gradle, contains('signingConfigs.getByName("release")'));
  });

  test('no text a rider sees still says Metro Sathi', () {
    final files = [
      ...Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
      ...Directory('android/app/src/main').listSync(recursive: true).whereType<File>().where(
          (f) => f.path.endsWith('.xml') || f.path.endsWith('.kt')),
      File('README.md'),
    ];
    final left = [
      for (final f in files)
        if (f.readAsStringSync().contains('Metro Sathi')) f.path,
    ];
    expect(left, isEmpty);
  });

  test('the app has its own icon, the station scene, at every size', () {
    final adaptive = File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(adaptive.existsSync(), isTrue);
    expect(adaptive.readAsStringSync(), contains('@mipmap/ic_launcher_foreground'));
    for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(File('android/app/src/main/res/mipmap-$d/ic_launcher_foreground.png').existsSync(), isTrue, reason: d);
      // The old icon was Flutter's own logo, 1443 bytes at xxxhdpi.
      expect(File('android/app/src/main/res/mipmap-$d/ic_launcher.png').lengthSync(), greaterThan(3000), reason: d);
    }
    // The three options tried on the phone are gone.
    expect(manifest, isNot(contains('activity-alias')));
  });
}
