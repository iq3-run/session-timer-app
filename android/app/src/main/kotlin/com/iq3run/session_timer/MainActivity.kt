package com.iq3run.session_timer

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var lineUnread: LineUnreadBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val bridge = LineUnreadBridge(applicationContext)
        lineUnread = bridge
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, LINE_UNREAD_METHOD_CHANNEL).setMethodCallHandler(bridge)
        EventChannel(messenger, LINE_UNREAD_EVENT_CHANNEL).setStreamHandler(bridge)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        lineUnread?.dispose()
        lineUnread = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        // Match lib/features/line_unread/line_unread_bridge.dart.
        const val LINE_UNREAD_METHOD_CHANNEL = "session_timer/line_unread"
        const val LINE_UNREAD_EVENT_CHANNEL = "session_timer/line_unread/snapshots"
    }
}
