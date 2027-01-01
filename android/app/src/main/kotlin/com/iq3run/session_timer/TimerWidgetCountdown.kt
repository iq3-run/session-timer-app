package com.iq3run.session_timer

import android.os.Build
import android.view.View
import android.widget.RemoteViews

/**
 * The countdown Chronometer/placeholder rendering shared by [TimerWidgetSync]
 * (the flash-driven display widget) and [TimerControlWidgetProvider] (the
 * button-driven controls widget). The base is the deadline in
 * `elapsedRealtime` terms.
 */
object TimerWidgetCountdown {
    // setChronometerCountDown is API 24+; on an older OS a count-down base
    // falls back to the static placeholder rather than a Chronometer that
    // would (wrongly) count up instead of down.
    fun RemoteViews.applyChronometerOrPlaceholder(base: Long?) {
        val effectiveBase = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) null else base
        if (effectiveBase != null) {
            setChronometer(R.id.chronometer, effectiveBase, null, true)
            setChronometerCountDown(R.id.chronometer, true)
            setViewVisibility(R.id.chronometer, View.VISIBLE)
            setViewVisibility(R.id.placeholder, View.GONE)
        } else {
            setViewVisibility(R.id.chronometer, View.GONE)
            setViewVisibility(R.id.placeholder, View.VISIBLE)
        }
    }
}
