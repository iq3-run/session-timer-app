package com.iq3run.session_timer

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * A widget that counts down to the time stored under [targetKey], by the device
 * clock. Redrawn when that clock is set: a `Chronometer` counts from boot and
 * would not notice.
 */
abstract class CountdownWidgetProvider(
    private val targetKey: String,
    private val layoutId: Int,
) : HomeWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_TIME_CHANGED) {
            super.onReceive(context, intent)
            return
        }
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, javaClass))
        if (ids.isNotEmpty()) onUpdate(context, manager, ids)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val targetEpochMs = widgetData.getString(targetKey, null)?.toLongOrNull()
        HomeWidgetChronometerPanel.update(
            context,
            appWidgetManager,
            appWidgetIds,
            layoutId = layoutId,
            base = targetEpochMs?.let { HomeWidgetTimeMath.countDownBase(it) },
            countDown = true,
            started = true,
        )
    }
}
