package com.iq3run.session_timer

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The link to the LINE unread add-on (a separate app, `addons/line-unread/`).
 * It binds to the add-on's `PanelService`, registers the conversations to
 * watch, and forwards the counts it gets back to Dart (`LineUnreadBridge` in
 * `lib/features/line_unread/`). Protocol v3: `plans/feat-external-panel.md`.
 *
 * Nothing is stored here. The binding is protected by the signature-level
 * permission `PANEL_DATA`, which this app defines, so the add-on only talks
 * to an app signed with the same key.
 */
class LineUnreadBridge(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {
    private class Registration(
        val chatIds: List<String>,
        val includeBody: Boolean,
        val messageLimit: Int,
    )

    private val main = Handler(Looper.getMainLooper())
    private val inbox = Messenger(Handler(Looper.getMainLooper()) { handleReply(it) })

    private var sink: EventChannel.EventSink? = null
    private var service: Messenger? = null
    private var connection: ServiceConnection? = null

    /** What Dart asked to watch. Sent again whenever the add-on's service (re)connects. */
    private var registration: Registration? = null

    /** `listCandidates` calls waiting for an answer, oldest first. */
    private val candidateWaiters = ArrayDeque<MethodChannel.Result>()

    /** `openChat` calls waiting for the add-on's action for their chat, oldest first. */
    private class OpenWaiter(val chatId: String, val result: MethodChannel.Result)

    private val openWaiters = ArrayDeque<OpenWaiter>()

    /** `markRead` calls made while the add-on was not reachable, sent after the next registration. */
    private val pendingMarkRead = LinkedHashSet<String>()

    /** The add-on answered with another protocol version: it would ignore `openChat`. */
    private var addonIncompatible = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAddonInstalled" -> result.success(isAddonInstalled())
            "connect" -> {
                val ids = (call.argument<List<*>>("chatIds") ?: emptyList<Any>())
                    .filterIsInstance<String>()
                val body = call.argument<Boolean>("includeBody") ?: false
                val limit = call.argument<Int>("messageLimit") ?: 1
                connect(ids, body, limit)
                result.success(null)
            }
            "disconnect" -> {
                disconnect()
                result.success(null)
            }
            "listCandidates" -> listCandidates(result)
            "markRead" -> {
                val chatId = call.argument<String>("chatId")
                if (chatId.isNullOrBlank()) result.error("badArguments", "chatId is missing", null) else {
                    markRead(chatId)
                    result.success(null)
                }
            }
            "openChat" -> {
                val chatId = call.argument<String>("chatId")
                if (chatId.isNullOrBlank()) result.error("badArguments", "chatId is missing", null) else openChat(chatId, result)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    /** Lets go of the add-on, e.g. when the Flutter engine goes away. */
    fun dispose() {
        disconnect()
        failWaiters("disposed")
        while (true) {
            val waiter = openWaiters.removeFirstOrNull() ?: break
            waiter.result.success(OPEN_UNAVAILABLE)
        }
        // Nothing is waiting any more, so the binding goes too.
        unbind()
        main.removeCallbacksAndMessages(null)
        sink = null
    }

    private fun isAddonInstalled(): Boolean =
        try {
            context.packageManager.getPackageInfo(ADDON_PACKAGE, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }

    private fun isAddonSignedLikeThisApp(): Boolean =
        try {
            context.packageManager.checkSignatures(context.packageName, ADDON_PACKAGE) ==
                PackageManager.SIGNATURE_MATCH
        } catch (_: RuntimeException) {
            false
        }

    private fun connect(chatIds: List<String>, includeBody: Boolean, messageLimit: Int) {
        registration =
            Registration(chatIds.take(MAX_TARGETS), includeBody, messageLimit.coerceIn(1, MAX_MESSAGES))
        if (!isAddonInstalled()) {
            emitStatus(STATUS_ADDON_NOT_INSTALLED)
            return
        }
        if (service != null) {
            sendRegister()
        } else {
            bind()
        }
    }

    private fun disconnect() {
        registration = null
        pendingMarkRead.clear()
        service?.let { target ->
            try {
                target.send(Message.obtain(null, MSG_UNREGISTER).apply { replyTo = inbox })
            } catch (_: RemoteException) {
                // Gone already.
            }
        }
        // Keep the binding while a candidates request is still waiting.
        if (candidateWaiters.isEmpty()) unbind()
    }

    private fun listCandidates(result: MethodChannel.Result) {
        if (!isAddonInstalled()) {
            result.error("addonNotInstalled", "The add-on is not installed", null)
            return
        }
        candidateWaiters.addLast(result)
        main.postDelayed(
            {
                if (candidateWaiters.remove(result)) {
                    result.error("timeout", "The add-on did not answer", null)
                    unbindIfIdle()
                }
            },
            CANDIDATES_TIMEOUT_MS,
        )
        if (service != null) {
            sendListCandidates()
        } else {
            bind()
        }
    }

    /** Asks the add-on to count [chatId] from none again. Nothing to do when it is not there. */
    private fun markRead(chatId: String) {
        if (registration == null || addonIncompatible) return
        if (service == null) {
            // Rebinding or registering again: send it once the add-on is back.
            if (pendingMarkRead.size < MAX_TARGETS) pendingMarkRead.add(chatId)
            return
        }
        sendMarkRead(chatId)
    }

    /** Sends it; when the add-on went away meanwhile, keeps it for the next registration. */
    private fun sendMarkRead(chatId: String) {
        val sent =
            send(MSG_MARK_READ, Bundle().apply {
                putInt(KEY_PROTOCOL, PROTOCOL_VERSION)
                putString(KEY_CHAT_ID, chatId)
            })
        if (!sent && registration != null && pendingMarkRead.size < MAX_TARGETS) pendingMarkRead.add(chatId)
    }

    /**
     * Opens the LINE conversation [chatId]: asks the add-on for the action the
     * conversation's notification carries and sends it from here, where the
     * app is in front (the add-on is not, and would be refused). With no
     * action (the notification is gone, the add-on is not connected or does
     * not answer, or the action was cancelled), LINE itself is started.
     */
    private fun openChat(chatId: String, result: MethodChannel.Result) {
        if (service == null || registration == null || addonIncompatible) {
            result.success(launchLine())
            return
        }
        val waiter = OpenWaiter(chatId, result)
        openWaiters.addLast(waiter)
        main.postDelayed(
            {
                if (openWaiters.remove(waiter)) result.success(launchLine())
            },
            OPEN_TIMEOUT_MS,
        )
        send(MSG_OPEN_CHAT, Bundle().apply {
            putInt(KEY_PROTOCOL, PROTOCOL_VERSION)
            putString(KEY_CHAT_ID, chatId)
        })
        if (service == null) {
            // The send failed (the add-on went away).
            if (openWaiters.remove(waiter)) result.success(launchLine())
        }
    }

    /** Nothing is going to answer these: start LINE for each instead of waiting out the timeout. */
    private fun launchForOpenWaiters() {
        while (true) {
            val waiter = openWaiters.removeFirstOrNull() ?: break
            waiter.result.success(launchLine())
        }
    }

    private fun handleOpenTarget(data: Bundle) {
        val chatId =
            try {
                data.getString(KEY_CHAT_ID)
            } catch (_: RuntimeException) {
                null
            }
        val waiter = openWaiters.firstOrNull { it.chatId == chatId } ?: return
        openWaiters.remove(waiter)
        val opener =
            if (data.getInt(KEY_PROTOCOL) == PROTOCOL_VERSION) openIntentOf(data) else null
        waiter.result.success(
            if (opener != null && sendOpener(opener)) OPEN_CHAT else launchLine(),
        )
    }

    @Suppress("DEPRECATION")
    private fun openIntentOf(data: Bundle): PendingIntent? =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                data.getParcelable(KEY_OPEN_INTENT, PendingIntent::class.java)
            } else {
                data.getParcelable(KEY_OPEN_INTENT) as? PendingIntent
            }
        } catch (_: RuntimeException) {
            null
        }

    /** True when LINE's own action was sent; false when it was cancelled or refused. */
    private fun sendOpener(opener: PendingIntent): Boolean =
        try {
            opener.send()
            true
        } catch (_: PendingIntent.CanceledException) {
            false
        } catch (_: RuntimeException) {
            false
        }

    /** Starts LINE's launcher activity. */
    private fun launchLine(): String {
        val intent = context.packageManager.getLaunchIntentForPackage(LINE_PACKAGE)
            ?: return OPEN_UNAVAILABLE
        return try {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            OPEN_APP
        } catch (_: RuntimeException) {
            OPEN_UNAVAILABLE
        }
    }

    private fun bind() {
        if (connection != null) return
        // The permission protects the add-on's service, not this app's choice of whom to
        // talk to: another app could hold the add-on's package name under a different key.
        if (!isAddonSignedLikeThisApp()) {
            emitStatus(STATUS_NOT_CONNECTED)
            failWaiters("The add-on is not signed with this app's key")
            return
        }
        val conn = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                service = Messenger(binder)
                if (registration != null) sendRegister()
                repeat(candidateWaiters.size) { sendListCandidates() }
            }

            override fun onServiceDisconnected(name: ComponentName) {
                // The system reconnects by itself; onServiceConnected registers again.
                service = null
                emitStatus(STATUS_NOT_CONNECTED)
                launchForOpenWaiters()
            }

            override fun onBindingDied(name: ComponentName) {
                service = null
                emitStatus(STATUS_NOT_CONNECTED)
                launchForOpenWaiters()
                // A dead binding does not come back; start a new one if still wanted.
                unbind()
                if (registration != null || candidateWaiters.isNotEmpty()) bind()
            }

            override fun onNullBinding(name: ComponentName) {
                // Nothing to talk to. Release it, so a later connect can try again.
                emitStatus(STATUS_NOT_CONNECTED)
                failWaiters("The add-on did not accept the connection")
                launchForOpenWaiters()
                unbind()
            }
        }
        val intent = Intent().setComponent(ComponentName(ADDON_PACKAGE, ADDON_SERVICE))
        val started =
            try {
                context.bindService(intent, conn, Context.BIND_AUTO_CREATE)
            } catch (_: SecurityException) {
                // The signature permission was not granted: another signing key, or
                // the add-on was installed before this app and not refreshed since.
                false
            }
        if (started) {
            connection = conn
        } else {
            // A failed bind still has to be released.
            runCatching { context.unbindService(conn) }
            emitStatus(STATUS_NOT_CONNECTED)
            failWaiters("Could not connect to the add-on")
        }
    }

    private fun unbind() {
        connection?.let { runCatching { context.unbindService(it) } }
        connection = null
        service = null
        addonIncompatible = false
    }

    private fun unbindIfIdle() {
        if (registration == null && candidateWaiters.isEmpty()) unbind()
    }

    private fun sendRegister() {
        val wanted = registration ?: return
        val data = Bundle().apply {
            putInt(KEY_PROTOCOL, PROTOCOL_VERSION)
            putStringArray(KEY_CHAT_IDS, wanted.chatIds.toTypedArray())
            putBoolean(KEY_INCLUDE_BODY, wanted.includeBody)
            putInt(KEY_MESSAGE_LIMIT, wanted.messageLimit)
        }
        send(MSG_REGISTER, data)
        // Messages are handled in order, so the registration is in place first.
        val pending = pendingMarkRead.toList()
        pendingMarkRead.clear()
        pending.forEach { sendMarkRead(it) }
    }

    private fun sendListCandidates() {
        send(MSG_LIST_CANDIDATES, Bundle().apply { putInt(KEY_PROTOCOL, PROTOCOL_VERSION) })
    }

    /** Sends [data] to the add-on. False when it could not be sent (not bound, or it went away). */
    private fun send(what: Int, data: Bundle): Boolean {
        val target = service ?: return false
        return try {
            target.send(
                Message.obtain(null, what).apply {
                    this.data = data
                    replyTo = inbox
                },
            )
            true
        } catch (_: RemoteException) {
            service = null
            emitStatus(STATUS_NOT_CONNECTED)
            false
        }
    }

    private fun handleReply(msg: Message): Boolean {
        val data = msg.data
        when (msg.what) {
            MSG_STATE -> {
                addonIncompatible = data.getInt(KEY_PROTOCOL) != PROTOCOL_VERSION
                emit(stateMap(data))
            }
            MSG_OPEN_TARGET -> handleOpenTarget(data)
            MSG_CANDIDATES -> {
                val waiter = candidateWaiters.removeFirstOrNull()
                if (waiter != null) {
                    if (data.getInt(KEY_PROTOCOL) != PROTOCOL_VERSION) {
                        waiter.error("incompatible", "The add-on uses another protocol version", null)
                    } else if (data.getString(KEY_STATUS) == STATUS_ACCESS_NOT_GRANTED) {
                        waiter.error("accessNotGranted", "Notification access is off", null)
                    } else {
                        waiter.success(candidateList(data))
                    }
                    unbindIfIdle()
                }
            }
        }
        return true
    }

    private fun stateMap(data: Bundle): Map<String, Any?> {
        if (data.getInt(KEY_PROTOCOL) != PROTOCOL_VERSION) return mapOf("status" to STATUS_INCOMPATIBLE)
        return mapOf(
            "status" to (data.getString(KEY_STATUS) ?: STATUS_NOT_CONNECTED),
            "rows" to bundleList(data, KEY_ROWS) { rowMap(it) },
        )
    }

    private fun candidateList(data: Bundle): List<Map<String, Any?>> =
        bundleList(data, KEY_CANDIDATES) {
            mapOf(
                "chatId" to it.getString(ROW_CHAT_ID),
                "title" to it.getString(ROW_TITLE),
                "count" to it.getInt(ROW_COUNT),
            )
        }

    private fun rowMap(row: Bundle): Map<String, Any?> =
        mapOf(
            "chatId" to row.getString(ROW_CHAT_ID),
            "title" to row.getString(ROW_TITLE),
            "count" to row.getInt(ROW_COUNT),
            "countIsLowerBound" to row.getBoolean(ROW_COUNT_IS_LOWER_BOUND),
            "latestSender" to row.getString(ROW_LATEST_SENDER),
            "latestText" to row.getString(ROW_LATEST_TEXT),
            "latestAtMs" to if (row.containsKey(ROW_LATEST_AT_MS)) row.getLong(ROW_LATEST_AT_MS) else null,
            "messages" to bundleList(row, ROW_MESSAGES) { messageMap(it) },
        )

    private fun messageMap(message: Bundle): Map<String, Any?> =
        mapOf(
            "sender" to message.getString(MESSAGE_SENDER),
            "text" to message.getString(MESSAGE_TEXT),
            "atMs" to if (message.containsKey(MESSAGE_AT_MS)) message.getLong(MESSAGE_AT_MS) else null,
        )

    @Suppress("DEPRECATION")
    private fun bundleList(
        data: Bundle,
        key: String,
        convert: (Bundle) -> Map<String, Any?>,
    ): List<Map<String, Any?>> =
        data.getParcelableArray(key)?.mapNotNull { (it as? Bundle)?.let(convert) } ?: emptyList()

    private fun emitStatus(status: String) = emit(mapOf("status" to status))

    private fun emit(event: Map<String, Any?>) {
        main.post { sink?.success(event) }
    }

    private fun failWaiters(message: String) {
        while (true) {
            val waiter = candidateWaiters.removeFirstOrNull() ?: break
            waiter.error("unreachable", message, null)
        }
    }

    private companion object {
        const val ADDON_PACKAGE = "com.iq3run.session_timer.addon.line"
        const val ADDON_SERVICE = "com.iq3run.session_timer.addon.line.PanelService"

        const val PROTOCOL_VERSION = 4
        const val MAX_TARGETS = 3
        const val MAX_MESSAGES = 20
        const val CANDIDATES_TIMEOUT_MS = 5000L
        const val OPEN_TIMEOUT_MS = 3000L

        const val LINE_PACKAGE = "jp.naver.line.android"

        // What Dart's LineOpenResult understands.
        const val OPEN_CHAT = "chat"
        const val OPEN_APP = "app"
        const val OPEN_UNAVAILABLE = "unavailable"

        // App -> add-on.
        const val MSG_REGISTER = 1
        const val MSG_UNREGISTER = 2
        const val MSG_LIST_CANDIDATES = 3
        const val MSG_OPEN_CHAT = 4
        const val MSG_MARK_READ = 5

        // Add-on -> app.
        const val MSG_STATE = 101
        const val MSG_CANDIDATES = 102
        const val MSG_OPEN_TARGET = 103

        const val KEY_PROTOCOL = "protocol"
        const val KEY_CHAT_IDS = "chatIds"
        const val KEY_INCLUDE_BODY = "includeBody"
        const val KEY_MESSAGE_LIMIT = "messageLimit"
        const val KEY_STATUS = "status"
        const val KEY_ROWS = "rows"
        const val KEY_CANDIDATES = "candidates"
        const val KEY_CHAT_ID = "chatId"
        const val KEY_OPEN_INTENT = "openIntent"

        const val ROW_CHAT_ID = "chatId"
        const val ROW_TITLE = "title"
        const val ROW_COUNT = "count"
        const val ROW_COUNT_IS_LOWER_BOUND = "countIsLowerBound"
        const val ROW_LATEST_SENDER = "latestSender"
        const val ROW_LATEST_TEXT = "latestText"
        const val ROW_LATEST_AT_MS = "latestAtMs"
        const val ROW_MESSAGES = "messages"

        const val MESSAGE_SENDER = "sender"
        const val MESSAGE_TEXT = "text"
        const val MESSAGE_AT_MS = "atMs"

        // What Dart's LineUnreadSnapshot.fromMap understands.
        const val STATUS_NOT_CONNECTED = "notConnected"
        const val STATUS_ADDON_NOT_INSTALLED = "addonNotInstalled"
        const val STATUS_INCOMPATIBLE = "incompatible"
        const val STATUS_ACCESS_NOT_GRANTED = "accessNotGranted"
    }
}
