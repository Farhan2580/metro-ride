package com.example.metro_sathi

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/// The home-screen widget: card, balance and when it was read. The app hands
/// it the text after each scan (lib/services/balance_widget.dart); tapping it
/// opens the app.
class BalanceWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.balance_widget).apply {
                setTextViewText(R.id.widget_card, widgetData.getString("card", "Dhaka Metro Ride"))
                setTextViewText(R.id.widget_balance, widgetData.getString("balance", "Tk —"))
                setTextViewText(R.id.widget_read, widgetData.getString("read", "Open the app and read your card"))
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
