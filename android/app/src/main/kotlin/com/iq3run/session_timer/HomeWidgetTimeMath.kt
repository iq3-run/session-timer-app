package com.iq3run.session_timer

import android.os.SystemClock

/**
 * Converts wall-clock ("epoch") state pushed from Flutter into a
 * [android.widget.Chronometer.setBase]-style value in
 * [SystemClock.elapsedRealtime] terms, so a widget's `Chronometer` can
 * free-run without further updates from this app.
 */
object HomeWidgetTimeMath {
    /**
     * Base for a `Chronometer` in count-down mode
     * ([android.widget.Chronometer.setCountDown]) so it continues ticking
     * into negative values past [targetEpochMs] instead of stopping at
     * zero — matching this app's own overdue display convention (see
     * `formatCountdown` in lib/core/clock/duration_format.dart).
     */
    fun countDownBase(
        targetEpochMs: Long,
        nowEpochMs: Long = System.currentTimeMillis(),
        elapsedMs: Long = SystemClock.elapsedRealtime(),
    ): Long = elapsedMs + (targetEpochMs - nowEpochMs)
}
