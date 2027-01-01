package com.iq3run.session_timer

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TimerWidgetFlashPointsTest {
    private val deadline = 1_000_000L

    @Test
    fun `each window ends at its point before the deadline`() {
        val ends = TimerWidgetFlashPoints.windows(deadline).map { it.second }

        assertEquals(listOf(700_000L, 820_000L, 940_000L, 1_000_000L), ends)
    }

    @Test
    fun `flashes inside a window only`() {
        assertTrue(TimerWidgetFlashPoints.isFlashing(deadline, deadline - 3_000))
        assertFalse(TimerWidgetFlashPoints.isFlashing(deadline, deadline - 3_001))
        assertFalse(TimerWidgetFlashPoints.isFlashing(deadline, deadline))
        assertFalse(TimerWidgetFlashPoints.isFlashing(null, deadline))
    }
}
