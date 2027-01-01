package com.iq3run.session_timer

/**
 * Mirrors `timerFlashPointsMinutes` + the exact-completion (0分) point from
 * lib/features/flash/flash_event.dart, and `flashAnimationDuration` from the
 * same file. Kept as plain data (not a shared constant with Dart, which
 * isn't possible across the platform boundary) — if the Dart side changes
 * these, update here too.
 */
object TimerWidgetFlashPoints {
    val MINUTES_BEFORE = listOf(5, 3, 1, 0)
    const val FLASH_WINDOW_MS = 3000L
    private const val MILLIS_PER_MINUTE = 60_000L

    /** One (windowStart, instant) pair per point, in `elapsedRealtime` milliseconds. */
    fun windows(deadlineElapsedMs: Long): List<Pair<Long, Long>> {
        return MINUTES_BEFORE.map { minutes ->
            val instant = deadlineElapsedMs - minutes * MILLIS_PER_MINUTE
            Pair(instant - FLASH_WINDOW_MS, instant)
        }
    }

    /**
     * Whether [nowElapsedMs] falls inside any of this timer's flash windows.
     * Half-open at the end so the moment a window's end alarm actually fires
     * doesn't still read as flashing.
     */
    fun isFlashing(deadlineElapsedMs: Long?, nowElapsedMs: Long): Boolean {
        if (deadlineElapsedMs == null) return false
        return windows(deadlineElapsedMs).any { (start, end) ->
            nowElapsedMs >= start && nowElapsedMs < end
        }
    }
}
