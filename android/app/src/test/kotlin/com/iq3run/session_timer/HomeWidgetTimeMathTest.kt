package com.iq3run.session_timer

import kotlin.test.Test
import kotlin.test.assertEquals

class HomeWidgetTimeMathTest {
    @Test
    fun `counts down what is left by the device clock`() {
        assertEquals(65_000, HomeWidgetTimeMath.countDownBase(160_000, nowEpochMs = 100_000, elapsedMs = 5_000))
    }

    @Test
    fun `goes on below zero once the time has passed`() {
        assertEquals(-35_000, HomeWidgetTimeMath.countDownBase(60_000, nowEpochMs = 100_000, elapsedMs = 5_000))
    }
}
