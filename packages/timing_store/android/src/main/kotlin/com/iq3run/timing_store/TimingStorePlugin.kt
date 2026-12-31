package com.iq3run.timing_store

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

private const val CHANNEL = "timing_store"

class TimingStorePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var binding: FlutterPlugin.FlutterPluginBinding

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        this.binding = binding
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            val store = TimingStore.of(binding.applicationContext)
            when (call.method) {
                "snapshot" -> result.success(encode(store.snapshot()))
                "append" -> result.success(append(store, call))
                "commit" -> result.success(commit(store, call))
                "checkpoint" -> result.success(store.checkpoint())
                "reset" -> result.success(store.reset())
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error(CHANNEL, e.toString(), null)
        }
    }

    private fun encode(snapshot: Snapshot): Map<String, Any> = when (snapshot) {
        is Snapshot.Ready -> mapOf("status" to "ready", "document" to snapshot.document.toString())
        is Snapshot.Corrupt -> mapOf("status" to "corrupt", "reason" to snapshot.reason)
        is Snapshot.NewerSchema -> mapOf("status" to "newerSchema", "schema" to snapshot.schema)
    }

    private fun append(store: DocumentStore, call: MethodCall): Long? = store.append(
        kind = call.required("kind"),
        target = call.required("target"),
        action = call.required("action"),
        args = JSONObject(call.required<String>("args")),
    )

    private fun commit(store: DocumentStore, call: MethodCall): Boolean = store.commit(
        storeId = call.required("storeId"),
        revision = call.required<Number>("revision").toLong(),
        state = JSONObject(call.required<String>("state")),
        processed = call.required<List<Number>>("processed").map { it.toLong() }.toSet(),
    )

    private fun <T> MethodCall.required(name: String): T = requireNotNull(argument<T>(name)) { "missing $name" }
}
