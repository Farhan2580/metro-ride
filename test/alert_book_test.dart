import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/alert_book.dart';
import 'package:metro_sathi/services/service_alerts.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime dhaka(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 6));

ServiceAlert push(String id, Map<String, String> data, {DateTime? sent, String title = 'Note'}) =>
    ServiceAlert.fromPush(id: id, title: title, sentAt: sent ?? dhaka(2027, 3, 8, 10), data: data);

void main() {
  final mon = dhaka(2027, 3, 8, 10); // Monday 8 Mar 2027, 10 am
  late AlertBook book;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    book = AlertBook();
    await book.load(now: mon);
  });

  test('a push delivered twice is kept once', () async {
    final a = push('m1', {'kind': 'closed'});
    expect(await book.add(a, now: mon), isTrue);
    expect(await book.add(a, now: mon), isFalse);
    expect(book.current(mon).where((x) => x.id == 'm1'), hasLength(1));
  });

  test('"running again" ends a closure that is on, and stays as a note for the day', () async {
    await book.add(push('closed', {'kind': 'closed'}), now: mon);
    expect(book.closureAt(mon), isNotNull);
    final later = mon.add(const Duration(hours: 2));
    await book.add(push('again', {'kind': 'normal'}, sent: later, title: 'Metro is running again'), now: later);
    expect(book.closureAt(later), isNull);
    expect(book.current(later).map((a) => a.id), ['again']);
  });

  test('"running again" leaves a closure announced for another day', () async {
    await book.add(push('eid', {'kind': 'closed', 'from': '2027-03-10', 'until': '2027-03-10'}), now: mon);
    await book.add(push('again', {'kind': 'normal'}), now: mon);
    expect(book.closureAt(dhaka(2027, 3, 10, 12))?.id, 'eid');
  });

  test('current: on now or starting within 2 days, soonest first; earlier: ended this week', () async {
    await book.add(push('far', {'from': '2027-03-20', 'until': '2027-03-20'}), now: mon);
    await book.add(push('soon', {'from': '2027-03-09', 'until': '2027-03-09'}), now: mon);
    await book.add(push('now', {}), now: mon);
    await book.add(push('past', {'from': '2027-03-05', 'until': '2027-03-05'}), now: mon);
    expect(book.current(mon).map((a) => a.id), ['now', 'soon']);
    expect(book.earlier(mon).map((a) => a.id), ['past']);
  });

  test('alerts are forgotten 7 days after they end', () async {
    await book.add(push('old', {'from': '2027-03-01', 'until': '2027-03-01'}), now: dhaka(2027, 3, 1, 9));
    final again = AlertBook();
    await again.load(now: mon);
    expect(again.earlier(mon).map((a) => a.id), ['old']);
    final weekLater = dhaka(2027, 3, 9, 10);
    await again.load(now: weekLater);
    expect(again.earlier(weekLater), isEmpty);
  });

  test('alerts survive a restart of the app', () async {
    await book.add(push('m1', {'kind': 'closed'}), now: mon);
    final again = AlertBook();
    await again.load(now: mon);
    expect(again.closureAt(mon)?.id, 'm1');
  });

  test('reload sees an alert another isolate saved', () async {
    final background = AlertBook();
    await background.load(now: mon);
    await background.add(push('bg', {'kind': 'closed'}), now: mon);
    expect(book.closureAt(mon), isNull);
    await book.reload(now: mon);
    expect(book.closureAt(mon)?.id, 'bg');
  });

  test('unseen until Notices is opened; the Friday note never counts', () async {
    final fri = dhaka(2027, 3, 12, 10);
    await book.load(now: fri);
    expect(book.current(fri).single.builtIn, isTrue);
    expect(book.unseen(fri), isFalse);
    await book.add(push('m1', {}, sent: fri), now: fri);
    expect(book.unseen(fri), isTrue);
    await book.markSeen(fri);
    expect(book.unseen(fri), isFalse);
    final again = AlertBook();
    await again.load(now: fri);
    expect(again.unseen(fri), isFalse);
  });

  test('closed stations: the ones listed, or all of them during a closure', () async {
    await book.add(push('two', {'kind': 'stations', 'stations': 'Farmgate, Mirpur 10'}), now: mon);
    expect(book.closedStationsAt(mon), {10, 5});
    await book.add(push('all', {'kind': 'closed'}), now: mon);
    expect(book.closedStationsAt(mon), hasLength(16));
  });

  test('the alerts switch is on unless turned off, and remembered', () async {
    expect(book.enabled, isTrue);
    await book.setEnabled(false);
    final again = AlertBook();
    await again.load(now: mon);
    expect(again.enabled, isFalse);
  });
}
