// Short sounds for the moments that matter (a card read, money landing on
// the card, your station coming up), and whether Live's trains are heard.
//
// Android plays the sounds (SoundPool, in MainActivity.kt) from
// assets/sounds, made by tool/sounds/make_sounds.js. Nothing plays while the
// phone is on silent or vibrate: Android checks before each sound, and tells
// the app when that changes, so Live can fall quiet too.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Sound {
  cardRead('card_read'),
  cardError('card_error'),
  paid('paid'),
  landed('landed'),
  alarm('alarm');

  /// The file's name in assets/sounds, without .wav.
  final String file;
  const Sound(this.file);
}

class Sounds {
  Sounds._();
  static final instance = Sounds._();

  static const channel = MethodChannel('metro_sathi/sound');
  static const _liveKey = 'live_sound';

  /// The phone is on silent or vibrate.
  final silent = ValueNotifier<bool>(false);

  /// Live's train sounds, as the speaker button on the map leaves them.
  final liveOn = ValueNotifier<bool>(true);

  /// Whether Live's trains may be heard now.
  bool get liveHeard => liveOn.value && !silent.value;

  bool _listening = false;

  Future<void> load() async {
    if (!_listening) {
      channel.setMethodCallHandler(_fromPhone);
      _listening = true;
    }
    final prefs = await SharedPreferences.getInstance();
    liveOn.value = prefs.getBool(_liveKey) ?? true;
    try {
      silent.value = await channel.invokeMethod<bool>('silent') ?? false;
    } catch (_) {
      // No sound player (tests, or the phone wouldn't say): assume not silent.
    }
  }

  Future<dynamic> _fromPhone(MethodCall call) async {
    if (call.method == 'silentChanged') silent.value = call.arguments == true;
  }

  Future<void> play(Sound sound) async {
    try {
      await channel.invokeMethod<void>('play', {'name': sound.file});
    } catch (_) {
      // A sound is a nicety; nothing waits on it.
    }
  }

  Future<void> setLiveOn(bool on) async {
    liveOn.value = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_liveKey, on);
  }
}
