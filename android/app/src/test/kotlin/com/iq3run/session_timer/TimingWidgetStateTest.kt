package com.iq3run.session_timer

import org.json.JSONObject
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TimingWidgetStateTest {
    @Test
    fun `reads the shared sample document`() {
        val sample = File("../../packages/timing_store/test_data/document.json").readText()

        val state = TimingWidgetState.of(JSONObject(sample))

        assertEquals(TimingWidgetState(0, 1000, 2000, 90000), state)
    }

    @Test
    fun `a new store has nothing running and no timer`() {
        val state = TimingWidgetState.of(JSONObject("""{"clock":{"base":5},"state":{}}"""))

        assertFalse(state.isStopwatchRunning)
        assertNull(state.timerDeadlineElapsed)
        assertNull(state.stopwatchBase)
        assertEquals(0, state.stopwatchAccumulatedMs)
    }

    @Test
    fun `converts T to elapsedRealtime with the base`() {
        val state = TimingWidgetState(
            clockBase = 10_000,
            stopwatchAccumulatedMs = 1_000,
            stopwatchRunningSinceT = 50_000,
            timerDeadlineT = 90_000,
        )

        assertTrue(state.isStopwatchRunning)
        assertEquals(80_000, state.timerDeadlineElapsed)
        // 1s before, plus what has passed since elapsed 40 000.
        assertEquals(39_000, state.stopwatchBase)
    }

    @Test
    fun `a paused stopwatch has its accumulated time and no base to count from`() {
        val document = """{"clock":{"base":5},"state":{"stopwatch":{"accumulatedMs":1000}}}"""

        val state = TimingWidgetState.of(JSONObject(document))

        assertNull(state.stopwatchBase)
        assertEquals(1_000, state.stopwatchAccumulatedMs)
    }
}
