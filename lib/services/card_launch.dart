// Holding a metro card to the phone opens Dhaka Metro Ride (an NFC-F intent filter
// in AndroidManifest.xml); MainActivity tells us, and the app reads the card
// straight away instead of waiting for a button.

import 'package:flutter/services.dart';

class CardLaunch {
  static const channel = MethodChannel('metro_sathi/launch');

  /// True, once, when the app was opened by holding a card to the phone.
  static Future<bool> launchedByCard() async {
    try {
      return await channel.invokeMethod<bool>('launchedByCard') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Calls [onCard] when a card is held to the phone while the app is open.
  static void listen(void Function() onCard) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'cardTapped') onCard();
    });
  }
}
