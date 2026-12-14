import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:metro_sathi/services/location_gate.dart';

/// A phone whose location switch, permission and precision the test sets,
/// counting what the gate asks for.
class FakePhone {
  bool on;
  bool turnsOn; // what the rider says to "Turn on location?"
  LocationPermission permission;
  LocationPermission afterRequest;
  bool precise;
  bool preciseAfterRequest;
  int turnOnAsked = 0, requested = 0;

  FakePhone({
    this.on = true,
    this.turnsOn = true,
    this.permission = LocationPermission.whileInUse,
    this.afterRequest = LocationPermission.whileInUse,
    this.precise = true,
    this.preciseAfterRequest = true,
  });

  LocationGate get gate => LocationGate(
        isOn: () async => on,
        turnOn: () async {
          turnOnAsked++;
          if (turnsOn) on = true;
          return turnsOn;
        },
        check: () async => permission,
        request: () async {
          requested++;
          permission = afterRequest;
          precise = preciseAfterRequest;
          return permission;
        },
        isPrecise: () async => precise,
        openSettings: () async => true,
      );
}

void main() {
  test('location on, allowed and precise: nothing to ask', () async {
    final phone = FakePhone();
    expect(await phone.gate.ensure(), isNull);
    expect(phone.turnOnAsked, 0);
    expect(phone.requested, 0);
  });

  test('location off: the rider is asked to turn it on, and the ride goes on', () async {
    final phone = FakePhone(on: false);
    expect(await phone.gate.ensure(), isNull);
    expect(phone.turnOnAsked, 1);
  });

  test('location off and left off', () async {
    final phone = FakePhone(on: false, turnsOn: false);
    expect(await phone.gate.ensure(), LocationProblem.off);
  });

  test('not yet allowed: asked once, and allowed', () async {
    final phone = FakePhone(permission: LocationPermission.denied);
    expect(await phone.gate.ensure(), isNull);
    expect(phone.requested, 1);
  });

  test('refused', () async {
    final phone = FakePhone(permission: LocationPermission.denied, afterRequest: LocationPermission.denied);
    expect(await phone.gate.ensure(), LocationProblem.denied);
  });

  test('blocked for good', () async {
    final phone = FakePhone(permission: LocationPermission.deniedForever);
    expect(await phone.gate.ensure(), LocationProblem.deniedForever);
  });

  test('approximate only: asked again, which lets Android offer precise', () async {
    final phone = FakePhone(precise: false);
    expect(await phone.gate.ensure(), isNull);
    expect(phone.requested, 1);
  });

  test('approximate, and kept approximate', () async {
    final phone = FakePhone(precise: false, preciseAfterRequest: false);
    expect(await phone.gate.ensure(), LocationProblem.approximate);
  });

  test('each problem says what is wrong and offers its fix', () {
    expect(locationHelp(LocationProblem.off).$2, 'Turn on location');
    expect(locationHelp(LocationProblem.denied).$2, 'Allow location');
    expect(locationHelp(LocationProblem.deniedForever).$2, 'Open settings');
    expect(locationHelp(LocationProblem.approximate).$1, contains('precise'));
    expect(locationHelp(LocationProblem.approximate).$2, 'Open settings');
  });
}
