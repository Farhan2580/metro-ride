// The Android side of opening the app, read straight from the manifest.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
  final activity = RegExp(r'<activity\b[^>]*android:name="\.MainActivity"[^>]*>').firstMatch(manifest)?.group(0);

  test('there is only ever one copy of the app, so a card held to the phone reaches the open one', () {
    // With singleTop, Android's NFC service opened a fresh copy of the app
    // inside its own task on every tap, then the icon opened yet another:
    // each copy started from scratch and a running ride was lost.
    expect(activity, isNotNull);
    expect(activity, contains('android:launchMode="singleTask"'));
  });

  test('a metro card still opens the app', () {
    expect(manifest, contains('android.nfc.action.TECH_DISCOVERED'));
  });

  test('metro alert reminders still fire after the phone restarts', () {
    // flutter_local_notifications needs these to fire a scheduled reminder
    // and to set the reminders again after a restart.
    expect(manifest, contains('android.permission.RECEIVE_BOOT_COMPLETED'));
    expect(manifest, contains('com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver'));
    expect(manifest, contains('com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver'));
  });

  test('a pushed metro alert lands on the metro alerts channel, with the app\'s own icon', () {
    String? meta(String name) =>
        RegExp('<meta-data\\s+android:name="$name"\\s+android:(?:value|resource)="([^"]+)"').firstMatch(manifest)?.group(1);
    expect(meta('com.google.firebase.messaging.default_notification_channel_id'), 'service_alerts');
    expect(meta('com.google.firebase.messaging.default_notification_icon'), '@drawable/ic_stat_metro');
    expect(File('android/app/src/main/res/drawable/ic_stat_metro.xml').existsSync(), isTrue);
  });
}
