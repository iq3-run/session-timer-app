package com.iq3run.timing_store

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

private const val SCHEMA = 1
private const val OPERATION_VERSION = 1
private const val MAX_PENDING = 100

/** What is on disk. An unreadable file is never overwritten except by [DocumentStore.reset]. */
sealed class Snapshot {
    data class Ready(val document: JSONObject) : Snapshot()
    data class Corrupt(val reason: String) : Snapshot()
    data class NewerSchema(val schema: Int) : Snapshot()
}

class StoreUnavailableException(snapshot: Snapshot) : IOException("timing store unavailable: $snapshot")

/** The environment a [DocumentStore] runs in; tests replace each part. */
class StoreEnvironment(
    val clock: () -> ClockReading,
    val newStoreId: () -> String,
    /** Atomically replaces `target` with `source`, or throws. */
    val replace: (source: File, target: File) -> Unit,
    /** A wall clock earlier than this cannot be right. */
    val earliestWall: Long,
)

// One instance per file: its monitor is the lock.
class DocumentStore(private val file: File, private val env: StoreEnvironment) {
    @Synchronized
    fun snapshot(): Snapshot {
        if (!file.exists()) return Snapshot.Ready(create())
        val snapshot = parse()
        if (snapshot is Snapshot.Ready) restoreClock(snapshot.document)
        return snapshot
    }

    /** Records an operation stamped with the current `T`; null when too many are pending. */
    @Synchronized
    fun append(kind: String, target: String, action: String, args: JSONObject): Long? {
        val doc = readable()
        val inbox = doc.getJSONArray("inbox")
        if (inbox.length() >= MAX_PENDING) return null
        val seq = doc.getLong("nextSeq")
        inbox.put(
            JSONObject().put("version", OPERATION_VERSION).put("seq", seq).put("kind", kind)
                .put("target", target).put("t", currentT(doc))
                .put("epoch", doc.getJSONObject("clock").getInt("uncertainEpoch")).put("action", action).put("args", args),
        )
        saveContent(doc.put("nextSeq", seq + 1))
        return seq
    }

    /** Refused when something was written since [storeId] and [revision] were read. */
    @Synchronized
    fun commit(storeId: String, revision: Long, state: JSONObject, processed: Set<Long>): Boolean {
        val doc = readable()
        if (doc.getString("storeId") != storeId || doc.getLong("revision") != revision) return false
        val inbox = doc.getJSONArray("inbox")
        val remaining = JSONArray()
        for (i in 0 until inbox.length()) {
            val operation = inbox.getJSONObject(i)
            if (operation.getLong("seq") !in processed) remaining.put(operation)
        }
        saveContent(doc.put("state", state).put("inbox", remaining))
        return true
    }

    /** Remembers "now", so that a later reboot measures its gap from here. */
    @Synchronized
    fun checkpoint() = save(readable())

    /** Replaces whatever is there. Only on the user's request. */
    @Synchronized
    fun reset() {
        create()
    }

    private fun readable(): JSONObject = when (val snapshot = snapshot()) {
        is Snapshot.Ready -> snapshot.document
        else -> throw StoreUnavailableException(snapshot)
    }

    private fun parse(): Snapshot = try {
        val doc = JSONObject(file.readText())
        val schema = doc.getInt("schema")
        when {
            schema > SCHEMA -> Snapshot.NewerSchema(schema)
            schema < SCHEMA -> Snapshot.Corrupt("unknown schema $schema")
            else -> Snapshot.Ready(validated(doc))
        }
    } catch (e: JSONException) {
        Snapshot.Corrupt(e.message ?: "not a timing document")
    }

    private fun validated(doc: JSONObject): JSONObject {
        doc.getString("storeId")
        doc.getLong("revision")
        doc.getLong("nextSeq")
        doc.getJSONObject("state")
        val inbox = doc.getJSONArray("inbox")
        for (i in 0 until inbox.length()) inbox.getJSONObject(i).getLong("seq")
        doc.getJSONObject("clock").getLong("base")
        doc.getJSONObject("clock").getInt("uncertainEpoch")
        checkpointOf(doc.getJSONObject("clock"))
        return doc
    }

    private fun create(): JSONObject {
        val doc = JSONObject().put("schema", SCHEMA).put("storeId", env.newStoreId())
            .put("revision", 0).put("nextSeq", 1).put("state", JSONObject()).put("inbox", JSONArray())
            .put("clock", JSONObject().put("base", 0).put("uncertainEpoch", 0))
        save(doc)
        return doc
    }

    /** Re-bases `T` after a reboot, once: the result is saved before anyone reads it. */
    private fun restoreClock(doc: JSONObject) {
        val clock = doc.getJSONObject("clock")
        val now = env.clock()
        val restored = TimeAxis.restore(checkpointOf(clock), clock.getLong("base"), now, env.earliestWall)
        if (!restored.rebooted && !restored.uncertain) return
        clock.put("base", restored.base)
        if (restored.uncertain) clock.put("uncertainEpoch", clock.getInt("uncertainEpoch") + 1)
        // A new revision, so that a state worked out before this is not committed.
        saveContent(doc)
    }

    private fun checkpointOf(clock: JSONObject): Checkpoint {
        val ckpt = clock.getJSONObject("ckpt")
        return Checkpoint(
            t = ckpt.getLong("t"),
            elapsed = ckpt.getLong("elapsed"),
            wall = ckpt.getLong("wall"),
            bootCount = if (ckpt.has("bootCount")) ckpt.getInt("bootCount") else null,
        )
    }

    private fun currentT(doc: JSONObject): Long = env.clock().elapsed + doc.getJSONObject("clock").getLong("base")

    private fun saveContent(doc: JSONObject) = save(doc.put("revision", doc.getLong("revision") + 1))

    private fun save(doc: JSONObject) {
        val clock = doc.getJSONObject("clock")
        val now = env.clock()
        clock.put(
            "ckpt",
            JSONObject().put("t", now.elapsed + clock.getLong("base")).put("elapsed", now.elapsed)
                .put("wall", now.wall).putOpt("bootCount", now.bootCount),
        )
        writeAtomically(doc.toString())
    }

    private fun writeAtomically(text: String) {
        val temp = File(file.path + ".tmp")
        FileOutputStream(temp).use {
            it.write(text.toByteArray())
            it.fd.sync()
        }
        env.replace(temp, file)
    }
}
