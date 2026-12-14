// The phone's notifications, set up once for the whole app: the Ride wake-up
// alert and the metro service alerts share it.

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class Notifications {
  static final plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// What a tapped notification asked for (its payload), while the app runs.
  static void Function(String? payload)? onTap;

  /// The small icon in the status bar: a plain white train, drawn for the app.
  static const icon = '@drawable/ic_stat_metro';

  static Future<void> init() async {
    if (_ready) return;
    await plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings(icon)),
      onDidReceiveNotificationResponse: (r) => onTap?.call(r.payload),
    );
    _ready = true;
  }

  static AndroidFlutterLocalNotificationsPlugin? get android =>
      plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
}
