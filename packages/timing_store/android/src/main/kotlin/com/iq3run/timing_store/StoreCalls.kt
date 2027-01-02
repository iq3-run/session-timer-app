package com.iq3run.timing_store

import org.json.JSONObject

/** The answer for a method this plugin does not have. */
object UnknownMethod

/**
 * Runs one call from Dart. The result must be something the message codec can
 * encode: in particular never `Unit`.
 */
class StoreCalls(
    private val store: DocumentStore,
    private val reference: ClockReferenceFile,
    private val bootCount: () -> Int?,
    private val argument: (String) -> Any?,
) {
    fun run(method: String): Any? = when (method) {
        "snapshot" -> encode(store.snapshot())
        "append" -> append()
        "commit" -> commit()
        "checkpoint" -> noReply(store::checkpoint)
        "reset" -> noReply(store::reset)
        "bootCount" -> bootCount()
        "readClockReference" -> reference.read()
        "writeClockReference" -> noReply { reference.write(required("text")) }
        else -> UnknownMethod
    }

    private fun noReply(action: () -> Unit): Any? {
        action()
        return null
    }

    private fun encode(snapshot: Snapshot): Map<String, Any> = when (snapshot) {
        is Snapshot.Ready -> mapOf("status" to "ready", "document" to snapshot.document.toString())
        is Snapshot.Corrupt -> mapOf("status" to "corrupt", "reason" to snapshot.reason)
        is Snapshot.NewerSchema -> mapOf("status" to "newerSchema", "schema" to snapshot.schema)
    }

    private fun append(): Long? = store.append(
        kind = required("kind"),
        target = required("target"),
        action = required("action"),
        args = JSONObject(required<String>("args")),
    )

    private fun commit(): Boolean = store.commit(
        storeId = required("storeId"),
        revision = required<Number>("revision").toLong(),
        state = JSONObject(required<String>("state")),
        processed = required<List<Number>>("processed").map { it.toLong() }.toSet(),
    )

    private inline fun <reified T> required(name: String): T =
        requireNotNull(argument(name) as? T) { "missing or mistyped $name" }
}
