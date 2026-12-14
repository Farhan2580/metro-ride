// What a metro alert push does on the phone: kept once, shown once, and
// reminded the night before and the morning of. Notifications are recorded
// here instead of being shown.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/alert_book.dart';
import 'package:metro_sathi/services/service_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime dhaka(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 6));

void main() {
  final book = AlertBook.instance;
  late DateTime now;
  late List<(int, String, String)> shown;
  late List<(int, DateTime, String)> scheduled;
  late List<int> cancelled;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = dhaka(2027, 3, 8, 10); // Monday 8 Mar 2027, 10 am in Dhaka
    book.clock = () => now;
    await book.load(now: now);
    shown = [];
    scheduled = [];
    cancelled = [];
    ServicePush.showNote = (id, title, body) async => shown.add((id, title, body));
    ServicePush.scheduleNote = (id, at, title, body) async => scheduled.add((id, at, title));
    ServicePush.cancelNote = (id) async => cancelled.add(id);
  });

  tearDown(() => book.clock = DateTime.now);

  test('a closure announced for Wednesday is kept, shown once, and reminded twice', () async {
    final added = await ServicePush.handlePush(
        'm1', 'No metro on Wednesday', 'Eid holiday', {'kind': 'closed', 'from': '2027-03-10'}, now,
        show: true);
    expect(added, isTrue);
    expect(book.current(dhaka(2027, 3, 10, 9)).map((a) => a.id), contains('m1'));
    expect(shown.map((s) => (s.$2, s.$3)), [('No metro on Wednesday', 'Eid holiday')]);
    final id = ServicePush.noteId('m1');
    expect(scheduled, [
      (id ^ 1, dhaka(2027, 3, 9, 21), 'Tomorrow: No metro on Wednesday'),
      (id, dhaka(2027, 3, 10, 6), 'Today: No metro on Wednesday'),
    ]);
  });

  test('the same push twice is shown once', () async {
    final data = {'kind': 'closed', 'from': '2027-03-10'};
    await ServicePush.handlePush('m1', 'No metro on Wednesday', '', data, now, show: true);
    final again = await ServicePush.handlePush('m1', 'No metro on Wednesday', '', data, now, show: true);
    expect(again, isFalse);
    expect(shown, hasLength(1));
    expect(scheduled, hasLength(2));
  });

  test('"running again" is shown, sets no reminder, and drops the reminder of the closure it ends', () async {
    now = dhaka(2027, 3, 8, 3); // 3 am: the closure's 6 am reminder is still to come
    await ServicePush.handlePush('shut', 'No metro today', '', {'kind': 'closed'}, now, show: true);
    expect(scheduled.map((s) => s.$3), ['Today: No metro today']);
    now = dhaka(2027, 3, 8, 3, 30);
    await ServicePush.handlePush('again', 'Metro is running again', '', {'kind': 'normal'}, now, show: true);
    expect(shown.map((s) => s.$2), ['No metro today', 'Metro is running again']);
    expect(scheduled, hasLength(1));
    expect(cancelled, containsAll([ServicePush.noteId('shut'), ServicePush.noteId('shut') ^ 1]));
    expect(book.closureAt(now), isNull);
  });

  test('a push with the trains-back time says it in the notification', () async {
    await ServicePush.handlePush('m1', 'No metro today', 'Eid holiday', {'kind': 'closed', 'back': 'Thursday 6:40 am'}, now,
        show: true);
    expect(shown.single.$3, 'Eid holiday. Trains back Thursday 6:40 am.');
  });

  test('received in the background, it is kept and reminded but not shown again', () async {
    await ServicePush.handlePush('m1', 'No metro on Wednesday', '', {'kind': 'closed', 'from': '2027-03-10'}, now,
        show: false);
    expect(shown, isEmpty);
    expect(scheduled, hasLength(2));
    expect(book.current(dhaka(2027, 3, 10, 9)).map((a) => a.id), contains('m1'));
  });

  test('with metro alerts off, a push is kept for the app but makes no noise', () async {
    await ServicePush.setEnabled(false);
    await ServicePush.handlePush('m1', 'No metro on Wednesday', '', {'kind': 'closed', 'from': '2027-03-10'}, now,
        show: true);
    expect(shown, isEmpty);
    expect(scheduled, isEmpty);
    expect(book.current(dhaka(2027, 3, 10, 9)).map((a) => a.id), contains('m1'));
  });

  test('turning metro alerts off drops the reminders, and on sets them again', () async {
    await ServicePush.handlePush('m1', 'No metro on Wednesday', '', {'kind': 'closed', 'from': '2027-03-10'}, now,
        show: true);
    scheduled.clear();
    final id = ServicePush.noteId('m1');
    await ServicePush.setEnabled(false);
    expect(book.enabled, isFalse);
    expect(cancelled, containsAll([id, id ^ 1]));
    await ServicePush.setEnabled(true);
    expect(book.enabled, isTrue);
    expect(scheduled.map((s) => s.$1), [id ^ 1, id]);
  });

  test('a message from Firebase is read: notification title, custom data and message id', () async {
    final m = RemoteMessage(
      messageId: '0:1700000000000%abc',
      sentTime: now,
      notification: const RemoteNotification(title: 'Two stations closed', body: 'Security check'),
      data: const {'kind': 'stations', 'stations': 'Farmgate, Karwan Bazar'},
    );
    await ServicePush.fromMessage(m, show: true);
    await ServicePush.fromMessage(m, show: true);
    expect(shown.map((s) => s.$2), ['Two stations closed']);
    expect(book.closedStationsAt(now), {10, 11});
  });

  test('a message with only data takes its title and text from the data', () async {
    final m = RemoteMessage(
      sentTime: now,
      data: const {'title': 'Trains running late', 'body': 'About 20 minutes', 'kind': 'delay'},
    );
    await ServicePush.fromMessage(m, show: true);
    expect(shown.map((s) => (s.$2, s.$3)), [('Trains running late', 'About 20 minutes')]);
  });

  test('a message with no title at all is ignored', () async {
    await ServicePush.fromMessage(RemoteMessage(sentTime: now, data: const {'kind': 'closed'}), show: true);
    expect(shown, isEmpty);
    expect(book.closureAt(now), isNull);
  });

  test('note ids stay the same from run to run and fit Android', () {
    expect(ServicePush.noteId('m1'), ServicePush.noteId('m1'));
    expect(ServicePush.noteId('m1'), isNot(ServicePush.noteId('m2')));
    expect(ServicePush.noteId('0:1700000000000%abc'), inInclusiveRange(0, 0x3fffffff));
    expect(ServicePush.noteId('m1'), 0x942e6feb & 0x3fffffff); // FNV-1a, not String.hashCode
  });
}
