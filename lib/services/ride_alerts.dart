// The Ride wake-up alert as a notification, so it reaches the rider even with
// the screen locked (the ride keeps running in a location foreground service).

import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notifications.dart';

class RideAlerts {
  /// Android 13+ asks the rider once; the alert and the ride notice need it.
  static Future<void> askPermission() async {
    await Notifications.init();
    await Notifications.android?.requestNotificationsPermission();
  }

  /// "Farmgate is next": a loud, buzzing notification.
  static Future<void> wake(String station) async {
    await Notifications.init();
    await Notifications.plugin.show(
      id: 7,
      title: '$station is next',
      body: 'Get ready to get off.',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'ride_wake',
          'Stop alerts',
          channelDescription: 'Buzzes before the stop you chose in Ride mode',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 900]),
          category: AndroidNotificationCategory.alarm,
        ),
      ),
    );
  }
}
