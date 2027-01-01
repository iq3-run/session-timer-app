package com.iq3run.session_timer

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import com.iq3run.session_timer.TimerWidgetCountdown.applyChronometerOrPlaceholder
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The "operable" timer widget: start/+30s/+1min/reset buttons, no flash effect — flash stays
 * exclusive to [TimerWidgetProvider]'s display-only widget. Doesn't share [TimerWidgetSync]:
 * that object drives a flash state machine this widget doesn't have, the same reason
 * [StopwatchWidgetProvider] doesn't share [HomeWidgetChronometerPanel].
 */
class TimerControlWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val base = TimingWidgetStore.read(context)?.timerDeadlineElapsed

        appWidgetIds.forEach { widgetId ->
            appWidgetManager.updateAppWidget(widgetId, buildViews(context, base))
        }
    }

    private fun buildViews(context: Context, base: Long?): RemoteViews {
        return RemoteViews(context.packageName, R.layout.timer_control_widget_layout).apply {
            setOnClickPendingIntent(
                R.id.widget_container,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            applyChronometerOrPlaceholder(base)
            applyButton(context, R.id.start_button, WidgetButton.TIMER_START)
            applyButton(context, R.id.add30_button, WidgetButton.TIMER_ADD_30)
            applyButton(context, R.id.add60_button, WidgetButton.TIMER_ADD_60)
            applyButton(context, R.id.reset_button, WidgetButton.TIMER_RESET)
        }
    }

    private fun RemoteViews.applyButton(context: Context, viewId: Int, button: WidgetButton) {
        setOnClickPendingIntent(viewId, TimingWidgetReceiver.pendingIntent(context, button))
    }
}
