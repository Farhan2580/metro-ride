import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/service_alerts.dart';

/// Dhaka wall-clock time as the UTC instant it is (Dhaka is UTC+6).
DateTime dhaka(int y, int m, int d, [int h = 0, int min = 0]) => DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 6));

void main() {
  final sent = dhaka(2027, 3, 8, 10); // Monday morning

  group('parseDhaka', () {
    test('a time is Dhaka time, whatever the phone is set to', () {
      expect(parseDhaka('2027-03-10 06:40'), DateTime.utc(2027, 3, 10, 0, 40));
    });
    test('a date alone is the start of that day, or its end', () {
      expect(parseDhaka('2027-03-10'), dhaka(2027, 3, 10));
      expect(parseDhaka('2027-03-10', endOfDay: true), DateTime.utc(2027, 3, 10, 17, 59, 59));
    });
    test('nonsense is null', () {
      expect(parseDhaka('next Thursday'), isNull);
      expect(parseDhaka(''), isNull);
      expect(parseDhaka('2027-13-40'), isNull);
    });
  });

  group('ServiceAlert.fromPush', () {
    test('with no data: info, from when it was sent, until the end of that day', () {
      final a = ServiceAlert.fromPush(id: 'm1', title: 'Hello', sentAt: sent);
      expect(a.kind, AlertKind.info);
      expect(a.from, sent);
      expect(a.until, DateTime.utc(2027, 3, 8, 17, 59, 59));
      expect(a.body, '');
      expect(a.back, isNull);
      expect(a.builtIn, isFalse);
    });

    test('kind is read without case; an unknown kind is info', () {
      expect(ServiceAlert.fromPush(id: 'a', title: 't', sentAt: sent, data: {'kind': ' CLOSED '}).kind, AlertKind.closed);
      expect(ServiceAlert.fromPush(id: 'b', title: 't', sentAt: sent, data: {'kind': 'xyz'}).kind, AlertKind.info);
    });

    test('an until before the from runs to the end of the from day', () {
      final a = ServiceAlert.fromPush(
          id: 'c', title: 't', sentAt: sent, data: {'from': '2027-03-11 06:40', 'until': '2027-03-10'});
      expect(a.from, dhaka(2027, 3, 11, 6, 40));
      expect(a.until, DateTime.utc(2027, 3, 11, 17, 59, 59));
    });

    test('a bad date falls back to the default instead of failing', () {
      final a = ServiceAlert.fromPush(id: 'd', title: 't', sentAt: sent, data: {'from': 'soon', 'until': '??'});
      expect(a.from, sent);
      expect(a.until, DateTime.utc(2027, 3, 8, 17, 59, 59));
    });

    test('station names match the open stations, ignoring case and spaces', () {
      final a = ServiceAlert.fromPush(
          id: 'e', title: 't', sentAt: sent, data: {'kind': 'stations', 'stations': 'farmgate, Mirpur 10 , Nowhere'});
      expect(a.stations, [10, 5]);
      expect(a.stationNames, ['farmgate', 'Mirpur 10', 'Nowhere']);
    });

    test('a JSON round trip keeps every field', () {
      final a = ServiceAlert.fromPush(id: 'f', title: 'No metro', body: 'Eid', sentAt: sent, data: {
        'kind': 'closed',
        'from': '2027-03-11',
        'until': '2027-03-11',
        'stations': 'Farmgate',
        'back': 'Friday 3 pm',
      });
      final b = ServiceAlert.fromJson(a.toJson());
      expect(
          [b.id, b.kind, b.title, b.body, b.from, b.until, b.stations, b.stationNames, b.back, b.builtIn],
          [a.id, a.kind, a.title, a.body, a.from, a.until, a.stations, a.stationNames, a.back, a.builtIn]);
    });

    test('coversAt and stopsTrains', () {
      final a = ServiceAlert.fromPush(
          id: 'g', title: 't', sentAt: sent, data: {'kind': 'closed', 'from': '2027-03-11', 'until': '2027-03-11'});
      expect(a.stopsTrains, isTrue);
      expect(a.coversAt(dhaka(2027, 3, 10, 23, 59)), isFalse);
      expect(a.coversAt(dhaka(2027, 3, 11, 12)), isTrue);
      expect(a.coversAt(dhaka(2027, 3, 12, 0, 1)), isFalse);
    });
  });

  group('fridayAlert', () {
    test('Friday morning: no trains until about 3 pm', () {
      final a = fridayAlert(dhaka(2027, 3, 12, 10))!; // 12 Mar 2027 is a Friday
      expect(a.title, 'No trains until about 3 pm (Friday)');
      expect(a.kind, AlertKind.hours);
      expect(a.builtIn, isTrue);
      expect(a.id, 'friday-2027-03-12');
      expect(a.until, dhaka(2027, 3, 12, 15));
    });
    test('none once the trains run, and none on other days', () {
      expect(fridayAlert(dhaka(2027, 3, 12, 16)), isNull);
      expect(fridayAlert(dhaka(2027, 3, 11, 10)), isNull);
    });
  });

  group('reminders', () {
    final eid = ServiceAlert.fromPush(
        id: 'eid', title: 'No metro', sentAt: sent, data: {'kind': 'closed', 'from': '2027-03-11', 'until': '2027-03-11'});

    test('the night before at 9 pm and that morning at 6 am', () {
      expect(reminders(eid, sent), [
        (dhaka(2027, 3, 10, 21), 'Tomorrow: No metro'),
        (dhaka(2027, 3, 11, 6), 'Today: No metro'),
      ]);
    });
    test('only the ones still ahead', () {
      expect(reminders(eid, dhaka(2027, 3, 10, 22)), [(dhaka(2027, 3, 11, 6), 'Today: No metro')]);
      expect(reminders(eid, dhaka(2027, 3, 11, 7)), isEmpty);
    });
  });

  group('whenText', () {
    final now = dhaka(2027, 3, 11, 9); // Thursday
    ServiceAlert at(String from, String until) =>
        ServiceAlert.fromPush(id: from, title: 't', sentAt: sent, data: {'from': from, 'until': until});

    test('today and other days, all day or between times', () {
      expect(whenText(at('2027-03-11', '2027-03-11'), now), 'Today, all day');
      expect(whenText(at('2027-03-11 06:00', '2027-03-11 15:00'), now), 'Today until 3:00 pm');
      expect(whenText(at('2027-03-12', '2027-03-12'), now), 'Tomorrow, all day');
      expect(whenText(at('2027-03-18', '2027-03-18'), now), 'Thu 18 Mar, all day');
      expect(whenText(at('2027-03-18 06:40', '2027-03-18 14:00'), now), 'Thu 18 Mar 6:40 am – 2:00 pm');
      expect(whenText(at('2027-03-18', '2027-03-20'), now), 'Thu 18 Mar – Sat 20 Mar');
    });
  });
}
