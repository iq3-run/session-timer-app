package com.iq3run.timing_store

/** One reading of the device clocks, in milliseconds. */
data class ClockReading(val elapsed: Long, val wall: Long, val bootCount: Int?)

/** The last moment at which `t` was known. */
data class Checkpoint(val t: Long, val elapsed: Long, val wall: Long, val bootCount: Int?)

/** `T = elapsed + base`. [uncertain] means time may have been lost or gained. */
data class Restored(val base: Long, val rebooted: Boolean, val uncertain: Boolean)

/**
 * The time axis timers and stopwatches are measured on. It follows
 * `elapsedRealtime` within a boot and estimates the gap across a reboot from the
 * wall clock, which the user can change: see the plan, section 4.4.
 */
object TimeAxis {
    private const val TOLERANCE_MS = 5_000L

    fun restore(last: Checkpoint, base: Long, now: ClockReading, earliestWall: Long): Restored {
        val bootKnown = last.bootCount != null && now.bootCount != null
        return when {
            now.elapsed < last.elapsed ->
                afterReboot(last, now, earliestWall, forceUncertain = bootKnown && last.bootCount == now.bootCount)
            bootKnown && last.bootCount == now.bootCount -> Restored(base, rebooted = false, uncertain = false)
            bootKnown -> afterReboot(last, now, earliestWall, forceUncertain = false)
            else -> Restored(base, rebooted = false, uncertain = !sameWallOffset(last, now))
        }
    }

    private fun sameWallOffset(last: Checkpoint, now: ClockReading): Boolean =
        kotlin.math.abs((now.wall - now.elapsed) - (last.wall - last.elapsed)) <= TOLERANCE_MS

    private fun afterReboot(
        last: Checkpoint,
        now: ClockReading,
        earliestWall: Long,
        forceUncertain: Boolean,
    ): Restored {
        val wallGap = now.wall - last.wall
        val wallIsNonsense = now.wall < earliestWall
        // The device has been up for `elapsed`, so at least that much has passed.
        val gap = if (wallIsNonsense) now.elapsed else maxOf(wallGap, now.elapsed)
        val contradiction = wallIsNonsense || wallGap < now.elapsed - TOLERANCE_MS
        return Restored(
            base = last.t + gap - now.elapsed,
            rebooted = true,
            uncertain = forceUncertain || contradiction,
        )
    }
}
