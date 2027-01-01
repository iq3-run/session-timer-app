package com.iq3run.session_timer

import android.appwidget.AppWidgetManager
import android.content.Context
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.iq3run.session_timer.TimerWidgetCountdown.applyChronometerOrPlaceholder
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * Redraws every [TimerWidgetProvider] instance from the timing store and
 * (re)arms [TimerWidgetFlashScheduler] for the next flash windows. Called
 * both from `onUpdate` (when Flutter asks for a redraw) and from
 * [TimerWidgetFlashReceiver] (when a previously scheduled flash tick
 * fires) — the same entry point either way, since both just mean "the
 * flash state may have changed, redraw now and re-plan ahead".
 *
 * Doesn't share [HomeWidgetChronometerPanel]: unlike the other two
 * Chronometer-driven display widgets, this one has a flash state the
 * shared panel doesn't model — the same reason [StopwatchWidgetProvider]
 * stays independent of it.
 */
object TimerWidgetSync {
    fun apply(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val deadline = TimingWidgetStore.read(context)?.timerDeadlineElapsed
        val flashing =
            TimerWidgetFlashPoints.isFlashing(deadline, SystemClock.elapsedRealtime())

        appWidgetIds.forEach { widgetId ->
            appWidgetManager.updateAppWidget(widgetId, buildViews(context, deadline, flashing))
        }
        TimerWidgetFlashScheduler.reschedule(context, deadline)
    }

    private fun buildViews(context: Context, base: Long?, flashing: Boolean): RemoteViews {
        return RemoteViews(context.packageName, R.layout.timer_widget_layout).apply {
            setOnClickPendingIntent(
                R.id.widget_container,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            applyFlashState(base, flashing)
        }
    }

    private fun RemoteViews.applyFlashState(base: Long?, flashing: Boolean) {
        setInt(
            R.id.widget_container,
            "setBackgroundResource",
            if (flashing) R.drawable.home_widget_background_flash else R.drawable.home_widget_background,
        )
        if (flashing) {
            // Mirrors FlashOverlay covering the whole screen with an opaque
            // amber box — the countdown is hidden, not just recolored,
            // while a flash window is open.
            setViewVisibility(R.id.label, View.GONE)
            setViewVisibility(R.id.chronometer, View.GONE)
            setViewVisibility(R.id.placeholder, View.GONE)
            return
        }
        setViewVisibility(R.id.label, View.VISIBLE)
        applyChronometerOrPlaceholder(base)
    }
}
