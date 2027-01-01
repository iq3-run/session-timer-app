package com.iq3run.session_timer

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent

/**
 * Fires when a [TimerWidgetFlashScheduler] alarm reaches its trigger time.
 * Not exported: only ever targeted by a `PendingIntent` this app creates
 * for its own scheduled ticks (see [TimingWidgetReceiver] for the same
 * exported=false reasoning).
 */
class TimerWidgetFlashReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val appWidgetIds =
            appWidgetManager.getAppWidgetIds(ComponentName(context, TimerWidgetProvider::class.java))
        if (appWidgetIds.isEmpty()) return
        // Re-arming mid-window delays the end alarm to AlarmManager's 5s minimum futurity.
        TimerWidgetSync.redraw(context, appWidgetManager, appWidgetIds)
    }
}
