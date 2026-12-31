package com.iq3run.timing_store

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import android.system.Os
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream

/** One file, one process-wide lock: every engine, receiver and provider goes through here. */
object TimingStore {
    private const val FILE = "timing_store.json"

    fun clock(context: Context): Map<String, Long> = mapOf(
        "elapsed" to SystemClock.elapsedRealtime(),
        "wall" to System.currentTimeMillis(),
        "bootCount" to Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1).toLong(),
    )

    @Synchronized
    fun read(context: Context): String = load(context).toString()

    @Synchronized
    fun append(context: Context, source: String): Long {
        val doc = load(context)
        val seq = doc.getLong("nextSeq")
        val now = clock(context)
        doc.getJSONArray("inbox").put(
            JSONObject().put("seq", seq).put("source", source)
                .put("elapsed", now["elapsed"]).put("bootCount", now["bootCount"]),
        )
        save(context, doc.put("nextSeq", seq + 1))
        return seq
    }

    /** Replaces the document only if nothing was written since [expectedRevision] was read. */
    @Synchronized
    fun commit(context: Context, expectedRevision: Long, next: String): Boolean {
        if (load(context).getLong("revision") != expectedRevision) return false
        save(context, JSONObject(next))
        return true
    }

    private fun file(context: Context) = File(context.noBackupFilesDir, FILE)

    private fun load(context: Context): JSONObject {
        val file = file(context)
        if (file.exists()) return JSONObject(file.readText())
        return JSONObject().put("revision", 0).put("nextSeq", 1)
            .put("inbox", JSONArray()).put("applied", JSONArray()).put("log", JSONArray())
    }

    private fun save(context: Context, doc: JSONObject) {
        doc.put("revision", doc.getLong("revision") + 1)
        val target = file(context)
        val temp = File(target.path + ".tmp")
        FileOutputStream(temp).use {
            it.write(doc.toString().toByteArray())
            it.fd.sync()
        }
        Os.rename(temp.path, target.path)
    }
}
