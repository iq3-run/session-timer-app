package com.iq3run.session_timer

/** The one timer the widgets show and operate. */
internal const val WIDGET_TIMER = "1"

// The same length the app's setup sheet starts with (timer_setup_sheet.dart).
private const val QUICK_START_MS = 300_000L
private const val ADD_30_MS = 30_000L
private const val ADD_60_MS = 60_000L

/** What a button records, as lib/core/timing/timing_operations.dart reads it. */
data class WidgetOperation(
    val kind: String,
    val target: String,
    val action: String,
    val ms: Long? = null,
)

private fun stopwatch(action: String) = WidgetOperation("stopwatch", "main", action)

private fun timer(action: String, ms: Long? = null) = WidgetOperation("timer", WIDGET_TIMER, action, ms)

/** The widget buttons. [host] and [path] make up the URI of each one's intent. */
enum class WidgetButton(val host: String, val path: String, val operation: WidgetOperation) {
    STOPWATCH_START("stopwatch", "start", stopwatch("start")),
    STOPWATCH_PAUSE("stopwatch", "pause", stopwatch("pause")),
    STOPWATCH_RESET("stopwatch", "reset", stopwatch("reset")),
    TIMER_START("timer", "start", timer("quickStart", QUICK_START_MS)),
    TIMER_ADD_30("timer", "add30", timer("addTime", ADD_30_MS)),
    TIMER_ADD_60("timer", "add60", timer("addTime", ADD_60_MS)),
    TIMER_RESET("timer", "reset", timer("reset"));

    companion object {
        fun of(host: String?, path: String?): WidgetButton? =
            entries.firstOrNull { it.host == host && it.path == path }
    }
}
