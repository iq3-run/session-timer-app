package com.iq3run.timing_store

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

private const val CHANNEL = "timing_store"

class TimingStorePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var binding: FlutterPlugin.FlutterPluginBinding

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        this.binding = binding
        val messenger = binding.binaryMessenger
        // Every call does file I/O, which must stay off the main thread.
        channel = MethodChannel(messenger, CHANNEL, StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            val context = binding.applicationContext
            val calls = StoreCalls(
                store = TimingStore.of(context),
                reference = TimingStore.clockReferenceOf(context),
                bootCount = { TimingStore.bootCount(context) },
                argument = { call.argument<Any>(it) },
            )
            val reply = calls.run(call.method)
            if (reply === UnknownMethod) result.notImplemented() else result.success(reply)
        } catch (e: Exception) {
            result.error(CHANNEL, e.toString(), null)
        }
    }
}
