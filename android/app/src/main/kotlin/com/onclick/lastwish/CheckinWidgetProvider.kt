package com.onclick.lastwish

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Widget na početnom zaslonu: rok sljedećeg javljanja + gumb "I'm OK" (javi se bez otvaranja aplikacije). */
class CheckinWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.checkin_widget).apply {
                setTextViewText(R.id.widget_line, widgetData.getString("lw_line", "Tap I'm OK to check in"))
                setTextViewText(R.id.widget_updated, widgetData.getString("lw_updated", ""))
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
                setOnClickPendingIntent(
                    R.id.widget_button,
                    HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("lastwish://checkin")),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
