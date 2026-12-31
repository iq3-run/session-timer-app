package com.iq3run.timing_store

import kotlin.test.Test
import kotlin.test.assertEquals

class TimeAxisTest {
    private val last = Checkpoint(t = 1_000_000, elapsed = 500_000, wall = 2_000_000_000_000, bootCount = 7)

    private fun restore(elapsed: Long, wallGap: Long, bootCount: Int?, from: Checkpoint = last) =
        TimeAxis.restore(from, BASE, ClockReading(elapsed, from.wall + wallGap, bootCount), earliestWall = 0)

    private fun tAt(restored: Restored, elapsed: Long) = elapsed + restored.base

    @Test
    fun `same boot ignores the wall clock`() {
        val restored = restore(elapsed = 600_000, wallGap = 9_999_999, bootCount = 7)

        assertEquals(Restored(BASE, rebooted = false, uncertain = false), restored)
    }

    @Test
    fun `reboot adds the wall clock gap`() {
        val restored = restore(elapsed = 40_000, wallGap = 100_000, bootCount = 8)

        assertEquals(1_100_000, tAt(restored, 40_000))
        assertEquals(false, restored.uncertain)
    }

    @Test
    fun `a wall clock set back counts the uptime and is uncertain`() {
        val restored = restore(elapsed = 40_000, wallGap = -3_600_000, bootCount = 8)

        assertEquals(1_040_000, tAt(restored, 40_000))
        assertEquals(true, restored.uncertain)
    }

    @Test
    fun `a nonsense wall clock counts only the uptime`() {
        val restored = TimeAxis.restore(last, BASE, ClockReading(40_000, 5, 8), earliestWall = 1_000)

        assertEquals(1_040_000, tAt(restored, 40_000))
        assertEquals(true, restored.uncertain)
    }

    @Test
    fun `a checkpoint weeks old is still measured from`() {
        val fortyFiveDays = 45L * 24 * 60 * 60 * 1000

        val restored = TimeAxis.restore(
            last, BASE, ClockReading(40_000, last.wall + fortyFiveDays, 8), earliestWall = last.wall,
        )

        assertEquals(1_000_000 + fortyFiveDays, tAt(restored, 40_000))
        assertEquals(false, restored.uncertain)
    }

    @Test
    fun `a checkpoint taken on a reset clock is not measured from`() {
        val reset = last.copy(wall = 5)

        val restored = TimeAxis.restore(reset, BASE, ClockReading(40_000, 2_000_000_000_000, 8), earliestWall = 1_000)

        assertEquals(1_040_000, tAt(restored, 40_000))
        assertEquals(true, restored.uncertain)
    }

    @Test
    fun `elapsed going back with the same boot count is an uncertain reboot`() {
        val restored = restore(elapsed = 40_000, wallGap = 100_000, bootCount = 7)

        assertEquals(1_100_000, tAt(restored, 40_000))
        assertEquals(true, restored.uncertain)
    }

    @Test
    fun `without a boot count a smaller elapsed is a reboot`() {
        val restored = restore(elapsed = 40_000, wallGap = 100_000, bootCount = null)

        assertEquals(1_100_000, tAt(restored, 40_000))
        assertEquals(false, restored.uncertain)
    }

    @Test
    fun `without a boot count an unchanged wall offset is the same boot`() {
        val restored = restore(elapsed = 600_000, wallGap = 101_000, bootCount = null)

        assertEquals(Restored(BASE, rebooted = false, uncertain = false), restored)
    }

    @Test
    fun `without a boot count a changed wall offset is uncertain`() {
        val restored = restore(elapsed = 600_000, wallGap = 900_000, bootCount = null)

        assertEquals(Restored(BASE, rebooted = false, uncertain = true), restored)
    }

    private companion object {
        const val BASE = 500_000L
    }
}
