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

// A reset clock is years off; the margin keeps a merely slow one from counting as reset.
private const val CLOCK_RESET_MARGIN_MS = 30L * 24 * 60 * 60 * 1000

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
            earliestWall = BuildConfig.BUILD_TIME_MS - CLOCK_RESET_MARGIN_MS,
        ),
    )

    private fun rename(source: File, target: File) {
        try {
            Os.rename(source.path, target.path)
        } catch (e: ErrnoException) {
            throw IOException("cannot rename ${source.path} to ${target.path}", e)
        }
    }

    private fun read(context: Context): ClockReading {
        val bootCount = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)
        return ClockReading(
            elapsed = SystemClock.elapsedRealtime(),
            wall = System.currentTimeMillis(),
            bootCount = bootCount.takeIf { it >= 0 },
        )
    }
}
