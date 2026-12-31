package com.iq3run.timing_store

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class TimingStorePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "timing_store")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "clock" -> result.success(TimingStore.clock(context))
                "read" -> result.success(TimingStore.read(context))
                "append" -> result.success(TimingStore.append(context, call.argument<String>("source")!!))
                "commit" -> result.success(
                    TimingStore.commit(
                        context,
                        call.argument<Number>("revision")!!.toLong(),
                        call.argument<String>("doc")!!,
                    ),
                )
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("timing_store", e.toString(), null)
        }
    }
}
