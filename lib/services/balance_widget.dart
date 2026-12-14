// The home-screen widget: the card's balance and when it was last read.
// Android draws it from BalanceWidgetProvider.kt and res/layout/balance_widget.xml;
// this side hands it the numbers after each scan.

import 'package:home_widget/home_widget.dart';

import '../models.dart';

class BalanceWidget {
  static Future<void> update(CardReading r) async {
    final t = r.readAt;
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    await HomeWidget.saveWidgetData<String>('card', '${r.isDemo ? 'Demo card' : 'MRT Pass'} •••• ${r.shortId}');
    await HomeWidget.saveWidgetData<String>('balance', 'Tk ${r.balance}');
    await HomeWidget.saveWidgetData<String>(
        'read', 'Read ${t.day} ${months[t.month - 1]}, $h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}');
    await HomeWidget.updateWidget(qualifiedAndroidName: 'com.example.metro_sathi.BalanceWidgetProvider');
  }
}
