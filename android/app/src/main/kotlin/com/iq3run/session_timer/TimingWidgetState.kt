package com.iq3run.session_timer

import org.json.JSONObject

/**
 * What the widgets show of the timing store's document. `T = elapsedRealtime + clockBase`, so
 * everything here converts to `elapsedRealtime` without reading the device clock.
 */
data class TimingWidgetState(
    val clockBase: Long,
    val stopwatchAccumulatedMs: Long = 0,
    val stopwatchRunningSinceT: Long? = null,
    val timerDeadlineT: Long? = null,
) {
    val isStopwatchRunning: Boolean get() = stopwatchRunningSinceT != null

    val timerDeadlineElapsed: Long? get() = timerDeadlineT?.minus(clockBase)

    /** The `Chronometer` base of the count-up. */
    fun stopwatchBase(nowElapsed: Long): Long {
        val since = stopwatchRunningSinceT ?: return nowElapsed - stopwatchAccumulatedMs
        return since - stopwatchAccumulatedMs - clockBase
    }

    companion object {
        /** Throws `JSONException` for a document it cannot read. */
        fun of(document: JSONObject): TimingWidgetState {
            val state = document.getJSONObject("state")
            val stopwatch = state.optJSONObject("stopwatch")
            val timer = state.optJSONObject("timers")?.optJSONObject(WIDGET_TIMER)
            return TimingWidgetState(
                clockBase = document.getJSONObject("clock").getLong("base"),
                stopwatchAccumulatedMs = stopwatch?.optionalLong("accumulatedMs") ?: 0,
                stopwatchRunningSinceT = stopwatch?.optionalLong("runningSinceT"),
                timerDeadlineT = timer?.optionalLong("deadlineT"),
            )
        }

        private fun JSONObject.optionalLong(name: String): Long? =
            if (has(name)) getLong(name) else null
    }
}
