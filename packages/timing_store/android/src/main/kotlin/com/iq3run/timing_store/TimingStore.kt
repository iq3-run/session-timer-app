package com.iq3run.timing_store

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import android.system.ErrnoException
import android.system.Os
import java.io.File
import java.io.IOException
import java.util.UUID

private const val FILE = "timing_store.json"
private const val CLOCK_REFERENCE_FILE = "clock_reference.json"

// 2026-01-01 UTC, before this app existed: only a reset clock reads earlier. It
// must not move with updates, or older checkpoints would start to look wrong.
private const val EARLIEST_PLAUSIBLE_WALL_MS = 1_767_225_600_000L

/** The process-wide [DocumentStore] used by every engine, receiver and widget. */
object TimingStore {
    @Volatile private var store: DocumentStore? = null

    fun of(context: Context): DocumentStore = store ?: synchronized(this) {
        store ?: create(context.applicationContext).also { store = it }
    }

    // noBackupFilesDir: a running timer must not reappear on another device.
    private fun create(context: Context) = DocumentStore(
        File(context.noBackupFilesDir, FILE),
        StoreEnvironment(
            clock = { read(context) },
            newStoreId = { UUID.randomUUID().toString() },
            replace = ::rename,
            earliestWall = EARLIEST_PLAUSIBLE_WALL_MS,
        ),
    )

    @Volatile private var reference: ClockReferenceFile? = null

    // Not backed up either: it describes this device's clock.
    fun clockReferenceOf(context: Context): ClockReferenceFile = reference ?: synchronized(this) {
        reference ?: ClockReferenceFile(
            File(context.applicationContext.noBackupFilesDir, CLOCK_REFERENCE_FILE),
            ::rename,
        ).also { reference = it }
    }

    /** Changes at every boot; null where the device does not count them. */
    fun bootCount(context: Context): Int? =
        Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1).takeIf { it >= 0 }

    private fun rename(source: File, target: File) {
        try {
            Os.rename(source.path, target.path)
        } catch (e: ErrnoException) {
            throw IOException("cannot rename ${source.path} to ${target.path}", e)
        }
    }

    private fun read(context: Context) = ClockReading(
        elapsed = SystemClock.elapsedRealtime(),
        wall = System.currentTimeMillis(),
        bootCount = bootCount(context),
    )
}
