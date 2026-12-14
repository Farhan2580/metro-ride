// Metro service alerts reaching the phone. A notice is sent from the
// Firebase console to the topic "service-alerts" (docs/service-alerts-how-to.md);
// each phone keeps it in the AlertBook, shows it, and reminds the rider at 9 pm
// the night before and at 6 am on the day. Built without
// android/app/google-services.json, Firebase doesn't start and everything else
// still works.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../theme.dart';
import 'alert_book.dart';
import 'notifications.dart';
import 'service_alerts.dart';

const serviceAlertsTopic = 'service-alerts';
const _channel = 'service_alerts';
const _channelName = 'Metro service alerts';
const _channelText = 'When the metro is closed, stations are closed or the hours change';
const _opensNotices = 'notices'; // the payload of every metro alert notification
const _askedKey = 'asked_notifications';

/// A push that came while the app was in the background or closed. Firebase
/// runs this in an isolate of its own; the app reloads what it kept when it
/// comes to the front.
@pragma('vm:entry-point')
Future<void> servicePushInBackground(RemoteMessage m) async {
  ServicePush._live = true;
  // Firebase showed a notification message itself; a data-only one it didn't.
  await ServicePush.fromMessage(m, show: m.notification == null);
}

class ServicePush {
  /// Whether the phone lets Dhaka Metro Ride show notifications; null until known.
  static final ValueNotifier<bool?> allowed = ValueNotifier(null);

  static bool _live = false; // on a phone, not in a test
  static bool _firebase = false; // Firebase started (google-services.json was built in)
  static AppLifecycleListener? _lifecycle;

  // What reaches the phone's notifications. Tests record these instead.
  @visibleForTesting
  static Future<void> Function(int id, String title, String body) showNote = _show;
  @visibleForTesting
  static Future<void> Function(int id, DateTime at, String title, String body) scheduleNote = _schedule;
  @visibleForTesting
  static Future<void> Function(int id) cancelNote = _cancel;

  /// The id of an alert's 6 am reminder; `^ 1` is its 9 pm reminder and `^ 2`
  /// the alert itself. FNV-1a, so an alert gets the same id in every run and
  /// isolate, which String.hashCode doesn't promise.
  static int noteId(String alertId) {
    var h = 0x811c9dc5;
    for (final b in utf8.encode(alertId)) {
      h = ((h ^ b) * 0x01000193) & 0xffffffff;
    }
    return h & 0x3fffffff;
  }

  /// Sets up the notifications and, when the app was built with Firebase,
  /// starts listening for pushes. [openNotices] runs when the rider taps a
  /// metro alert.
  static Future<void> start({required void Function() openNotices}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    _live = true;
    Notifications.onTap = (payload) {
      if (payload == _opensNotices) openNotices();
    };
    try {
      await Notifications.init();
      await Notifications.android?.createNotificationChannel(const AndroidNotificationChannel(
        _channel,
        _channelName,
        description: _channelText,
        importance: Importance.high,
      ));
      final launch = await Notifications.plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true && launch?.notificationResponse?.payload == _opensNotices) {
        openNotices();
      }
    } catch (e) {
      debugPrint('Metro alerts: notifications not ready: $e');
    }
    await refreshAllowed();
    _lifecycle ??= AppLifecycleListener(onResume: () {
      AlertBook.instance.reload(); // a push may have come in the background
      refreshAllowed();
    });

    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Metro alerts: Firebase is not set up, so no pushes: $e');
      return;
    }
    _firebase = true;
    FirebaseMessaging.onBackgroundMessage(servicePushInBackground);
    _subscribe(AlertBook.instance.enabled);
    // In front, Firebase shows nothing: the app shows it.
    FirebaseMessaging.onMessage.listen((m) => fromMessage(m, show: true));
    FirebaseMessaging.onMessageOpenedApp.listen((m) async {
      await fromMessage(m, show: false);
      openNotices();
    });
    final first = await FirebaseMessaging.instance.getInitialMessage();
    if (first != null) {
      await fromMessage(first, show: false);
      openNotices();
    }
  }

  /// Android 13 and later: asks for notifications once, at the first launch.
  static Future<void> askOnce() async {
    if (!_live) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) ?? false) return;
    await prefs.setBool(_askedKey, true);
    try {
      await Notifications.init();
      await Notifications.android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('Metro alerts: could not ask for notifications: $e');
    }
    await refreshAllowed();
  }

  static Future<void> refreshAllowed() async {
    if (!_live) return;
    try {
      await Notifications.init();
      allowed.value = await Notifications.android?.areNotificationsEnabled();
    } catch (_) {}
  }

  /// The Notices switch. Off: no pushes (the topic is left) and no reminders.
  static Future<void> setEnabled(bool on) async {
    final book = AlertBook.instance;
    await book.setEnabled(on);
    _subscribe(on);
    final now = book.clock();
    for (final a in book.alerts) {
      if (!a.until.isAfter(now)) continue;
      if (on) {
        await _remind(a, now);
      } else {
        await _cancelReminders(a);
      }
    }
  }

  /// Reads a Firebase message: its title and text, the custom data the sender
  /// added, and its message id (so the same push is kept once).
  static Future<bool> fromMessage(RemoteMessage m, {required bool show}) async {
    final data = {for (final e in m.data.entries) e.key: '${e.value}'};
    final title = (m.notification?.title ?? data['title'] ?? '').trim();
    if (title.isEmpty) return false;
    final body = m.notification?.body ?? data['body'] ?? '';
    final sent = m.sentTime ?? AlertBook.instance.clock();
    final id = m.messageId ?? 'push-${sent.millisecondsSinceEpoch}-$title';
    await AlertBook.instance.reload(); // another isolate may have kept pushes since
    return handlePush(id, title, body, data, sent, show: show);
  }

  /// Keeps the alert; if it's new and metro alerts are on, shows it (when
  /// [show]) and sets its reminders. False for a push already kept.
  static Future<bool> handlePush(String id, String title, String body, Map<String, String> data, DateTime sent,
      {required bool show}) async {
    final book = AlertBook.instance;
    final now = book.clock();
    final alert = ServiceAlert.fromPush(id: id, title: title, body: body, data: data, sentAt: sent);
    // "Running again" ends what is on now, and their reminders go with them.
    final ending = alert.kind == AlertKind.normal ? [for (final a in book.alerts) if (a.coversAt(now)) a] : const [];
    if (!await book.add(alert, now: now)) return false;
    for (final a in ending) {
      await _cancelReminders(a);
    }
    if (!book.enabled) return true;
    if (show && alert.until.isAfter(now)) await showNote(noteId(id) ^ 2, alert.title, _text(alert));
    await _remind(alert, now);
    return true;
  }

  /// The notification text: the notice's own words, then when trains come back.
  static String _text(ServiceAlert a) {
    var body = a.body.trim();
    if (a.back != null) {
      if (body.isNotEmpty && !RegExp(r'[.!?]$').hasMatch(body)) body = '$body.';
      body = '$body Trains back ${a.back}.'.trim();
    }
    return body;
  }

  static Future<void> _remind(ServiceAlert a, DateTime now) async {
    if (a.kind == AlertKind.normal) return;
    for (final (at, title) in reminders(a, now)) {
      final evening = dhakaWall(at).hour == 21;
      await scheduleNote(noteId(a.id) ^ (evening ? 1 : 0), at, title, _text(a));
    }
  }

  static Future<void> _cancelReminders(ServiceAlert a) async {
    final id = noteId(a.id);
    await cancelNote(id);
    await cancelNote(id ^ 1);
  }

  static void _subscribe(bool on) {
    if (!_firebase) return;
    final fm = FirebaseMessaging.instance;
    // Offline, this finishes once the phone is back online.
    unawaited((on ? fm.subscribeToTopic(serviceAlertsTopic) : fm.unsubscribeFromTopic(serviceAlertsTopic))
        .catchError((Object e) => debugPrint('Metro alerts: topic: $e')));
  }

  static NotificationDetails _details(String body) => NotificationDetails(
        android: AndroidNotificationDetails(
          _channel,
          _channelName,
          channelDescription: _channelText,
          importance: Importance.high,
          priority: Priority.high,
          color: brandGreen,
          styleInformation: body.isEmpty ? null : BigTextStyleInformation(body),
        ),
      );

  static Future<void> _show(int id, String title, String body) async {
    if (!_live) return;
    try {
      await Notifications.init();
      await Notifications.plugin
          .show(id: id, title: title, body: body, notificationDetails: _details(body), payload: _opensNotices);
    } catch (e) {
      debugPrint('Metro alerts: not shown: $e');
    }
  }

  static Future<void> _schedule(int id, DateTime at, String title, String body) async {
    if (!_live) return;
    try {
      await Notifications.init();
      await Notifications.plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        notificationDetails: _details(body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: _opensNotices,
      );
    } catch (e) {
      debugPrint('Metro alerts: reminder not set: $e');
    }
  }

  static Future<void> _cancel(int id) async {
    if (!_live) return;
    try {
      await Notifications.init();
      await Notifications.plugin.cancel(id: id);
    } catch (e) {
      debugPrint('Metro alerts: reminder not cancelled: $e');
    }
  }
}
