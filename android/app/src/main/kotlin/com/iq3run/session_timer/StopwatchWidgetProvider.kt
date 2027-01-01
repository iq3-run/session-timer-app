package com.iq3run.session_timer

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Unlike the other three (display-only) widgets, this one has its own start/pause and reset
 * buttons, so it doesn't share [HomeWidgetChronometerPanel] — that panel assumes the whole
 * container is a single "open the app" tap target, which no longer holds once two child views
 * need their own [RemoteViews.setOnClickPendingIntent].
 */
class StopwatchWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val state = TimingWidgetStore.read(context)

        appWidgetIds.forEach { widgetId ->
            appWidgetManager.updateAppWidget(widgetId, buildViews(context, state))
        }
    }

    private fun buildViews(context: Context, state: TimingWidgetState?): RemoteViews {
        return RemoteViews(context.packageName, R.layout.stopwatch_widget_layout).apply {
            applyOpenAppIntent(context)
            applyElapsedTime(context, state)
            applyToggleButton(context, isRunning = state?.isStopwatchRunning ?: false)
            applyResetButton(context)
        }
    }

    private fun RemoteViews.applyOpenAppIntent(context: Context) {
        setOnClickPendingIntent(
            R.id.widget_container,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
        )
    }

    private fun RemoteViews.applyElapsedTime(context: Context, state: TimingWidgetState?) {
        val base = state?.stopwatchBase
        if (base != null) {
            setChronometer(R.id.chronometer, base, null, true)
            setViewVisibility(R.id.chronometer, View.VISIBLE)
            setViewVisibility(R.id.placeholder, View.GONE)
        } else {
            setTextViewText(R.id.placeholder, stoppedText(context, state))
            setViewVisibility(R.id.chronometer, View.GONE)
            setViewVisibility(R.id.placeholder, View.VISIBLE)
        }
    }

    /**
     * Fixed text, because even a stopped `Chronometer` works out its time when the launcher applies
     * the views, which can be long after they were built. Formatted as the `Chronometer` does.
     */
    private fun stoppedText(context: Context, state: TimingWidgetState?): String =
        if (state == null) {
            context.getString(R.string.home_widget_placeholder)
        } else {
            DateUtils.formatElapsedTime(state.stopwatchAccumulatedMs / DateUtils.SECOND_IN_MILLIS)
        }

    private fun RemoteViews.applyToggleButton(context: Context, isRunning: Boolean) {
        val glyphRes =
            if (isRunning) {
                R.string.home_widget_stopwatch_toggle_pause_glyph
            } else {
                R.string.home_widget_stopwatch_toggle_start_glyph
            }
        val descriptionRes =
            if (isRunning) {
                R.string.home_widget_stopwatch_toggle_pause_description
            } else {
                R.string.home_widget_stopwatch_toggle_start_description
            }
        setTextViewText(R.id.toggle_button, context.getString(glyphRes))
        setContentDescription(R.id.toggle_button, context.getString(descriptionRes))
        // What the button shows is what it does, even if the widget is out of date.
        val button = if (isRunning) WidgetButton.STOPWATCH_PAUSE else WidgetButton.STOPWATCH_START
        setOnClickPendingIntent(R.id.toggle_button, TimingWidgetReceiver.pendingIntent(context, button))
    }

    private fun RemoteViews.applyResetButton(context: Context) {
        setOnClickPendingIntent(
            R.id.reset_button,
            TimingWidgetReceiver.pendingIntent(context, WidgetButton.STOPWATCH_RESET),
        )
    }
}
