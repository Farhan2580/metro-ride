// Before a ride: is the phone's location on, allowed, and precise? Asks for
// what's missing, the way Android offers it, and says what's still wrong.

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

enum LocationProblem { off, denied, deniedForever, approximate }

/// What to tell the rider about [problem], and the button that fixes it.
(String, String) locationHelp(LocationProblem problem) => switch (problem) {
      LocationProblem.off => (
          'Location is off. Ride follows the train by GPS, so it needs location on.',
          'Turn on location'
        ),
      LocationProblem.denied => ('Ride needs your location while a ride is running.', 'Allow location'),
      LocationProblem.deniedForever => (
          'Location is blocked for Dhaka Metro Ride. Allow it in Settings › Permissions › Location.',
          'Open settings'
        ),
      LocationProblem.approximate => (
          'Ride needs precise location to tell one station from the next. Turn on "Use precise location" in Settings.',
          'Open settings'
        ),
    };

class LocationGate {
  LocationGate({
    required this.isOn,
    required this.turnOn,
    required this.check,
    required this.request,
    required this.isPrecise,
    required this.openSettings,
  });

  /// Whether location is switched on.
  final Future<bool> Function() isOn;

  /// Asks the rider to switch location on; true if they did.
  final Future<bool> Function() turnOn;
  final Future<LocationPermission> Function() check;
  final Future<LocationPermission> Function() request;
  final Future<bool> Function() isPrecise;

  /// Opens this app's page in the phone's settings.
  final Future<bool> Function() openSettings;

  static const _channel = MethodChannel('metro_sathi/location');

  /// The phone's own location, permission and settings.
  static final instance = LocationGate(
    isOn: Geolocator.isLocationServiceEnabled,
    turnOn: _turnOn,
    check: Geolocator.checkPermission,
    request: Geolocator.requestPermission,
    isPrecise: () async => await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.precise,
    openSettings: Geolocator.openAppSettings,
  );

  /// Android's own "Turn on location?" dialog, which switches it on in place.
  /// Where that can't be shown, the location settings page instead.
  static Future<bool> _turnOn() async {
    try {
      return await _channel.invokeMethod<bool>('turnOn') ?? false;
    } on MissingPluginException {
      await Geolocator.openLocationSettings();
    } on PlatformException {
      await Geolocator.openLocationSettings();
    }
    return false;
  }

  /// Asks for whatever a ride still needs. Null when nothing is missing.
  Future<LocationProblem?> ensure() async {
    var p = await check();
    var asked = false;
    if (p == LocationPermission.denied) {
      p = await request();
      asked = true;
    }
    if (p == LocationPermission.deniedForever) return LocationProblem.deniedForever;
    if (p == LocationPermission.denied) return LocationProblem.denied;
    // Asking again is how Android offers to make approximate location precise.
    if (!await isPrecise()) {
      if (!asked) await request();
      if (!await isPrecise()) return LocationProblem.approximate;
    }
    if (!await isOn() && !await turnOn()) return LocationProblem.off;
    return null;
  }
}
