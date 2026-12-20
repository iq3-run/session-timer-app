package com.iq3run.session_timer.addon.line

import android.app.Service
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.Process
import android.os.RemoteException
import android.provider.Settings
import android.service.notification.NotificationListenerService

/**
 * What the session-timer app talks to. Manifest-protected by a signature
 * permission the main app defines, and each message's sender is checked to
 * share this add-on's signing certificate. Replies carry counts and, only when
 * the app asked for them, the latest sender and text.
 *
 * A registration lives only as long as this service does; the app must register
 * again after it reconnects.
 */
class PanelService : Service() {
    private class Registration(
        val chatIds: List<String>,
        val includeBody: Boolean,
        val messageLimit: Int,
    )

    private val main = Handler(Looper.getMainLooper())
    private val clients = LinkedHashMap<Messenger, Registration>()
    private val push = Runnable { pushToClients() }
    private val messenger = Messenger(Handler(Looper.getMainLooper()) { handle(it) })

    override fun onCreate() {
        super.onCreate()
        Runtime.attach(this)
    }

    override fun onBind(intent: Intent?): IBinder = messenger.binder

    override fun onUnbind(intent: Intent?): Boolean {
        // Which client left is not known here; dead ones are dropped when a send fails.
        return false
    }

    override fun onDestroy() {
        main.removeCallbacks(push)
        Runtime.detach(this)
        super.onDestroy()
    }

    private fun handle(msg: Message): Boolean {
        val reply = msg.replyTo ?: return true
        // The manifest permission already limits who can bind; this also checks
        // who sent each message, in case the permission was claimed by another app.
        if (!isTrustedSender(msg.sendingUid)) return true
        when (msg.what) {
            Protocol.MSG_REGISTER -> {
                val data = msg.data
                val registration =
                    try {
                        val ids =
                            data.getStringArray(Protocol.KEY_CHAT_IDS).orEmpty()
                                .filter { it.isNotBlank() }
                                .distinct()
                                .take(Protocol.MAX_TARGETS)
                        Registration(
                            ids,
                            data.getBoolean(Protocol.KEY_INCLUDE_BODY, false),
                            data.getInt(Protocol.KEY_MESSAGE_LIMIT, 1).coerceIn(1, Protocol.MAX_MESSAGES),
                        )
                    } catch (_: RuntimeException) {
                        // A malformed Bundle (e.g. BadParcelableException): ignore it.
                        return true
                    }
                clients[reply] = registration
                requestRebindIfNeeded()
                send(reply, clients.getValue(reply))
                scheduleNext()
            }
            Protocol.MSG_UNREGISTER -> clients.remove(reply)
            Protocol.MSG_LIST_CANDIDATES -> sendCandidates(reply)
            Protocol.MSG_OPEN_CHAT -> {
                val chatId =
                    try {
                        msg.data.getString(Protocol.KEY_CHAT_ID)
                    } catch (_: RuntimeException) {
                        null
                    }
                sendOpenTarget(reply, chatId)
            }
        }
        return true
    }

    /** Sends the current state to every registered app. */
    fun pushToClients() {
        main.removeCallbacks(push)
        // Apply due resets even when no row is read (no targets, access off), so
        // scheduleNext does not keep finding an already-past change time.
        Runtime.tracker.expire(System.currentTimeMillis())
        for ((client, registration) in clients.entries.toList()) send(client, registration)
        scheduleNext()
    }

    private fun scheduleNext() {
        main.removeCallbacks(push)
        if (clients.isEmpty()) return
        val now = System.currentTimeMillis()
        val at = Runtime.tracker.nextChangeAt() ?: return
        main.postDelayed(push, (at - now).coerceAtLeast(0L) + 20L)
    }

    private fun send(client: Messenger, registration: Registration) {
        val now = System.currentTimeMillis()
        val granted = isAccessGranted()
        val status =
            when {
                !granted -> Protocol.STATUS_ACCESS_NOT_GRANTED
                registration.chatIds.isEmpty() -> Protocol.STATUS_NO_TARGETS
                else -> Protocol.STATUS_READY
            }
        val rows =
            if (status == Protocol.STATUS_READY) {
                Runtime.tracker.rows(
                    registration.chatIds,
                    registration.includeBody,
                    now,
                    registration.messageLimit,
                )
            } else {
                emptyList()
            }
        val data =
            Bundle().apply {
                putInt(Protocol.KEY_PROTOCOL, Protocol.VERSION)
                putString(Protocol.KEY_STATUS, status)
                putParcelableArray(Protocol.KEY_ROWS, rows.map { it.toBundle() }.toTypedArray())
            }
        deliver(client, Protocol.MSG_STATE, data)
    }

    private fun sendCandidates(client: Messenger) {
        val list = Runtime.tracker.candidates(System.currentTimeMillis())
        val data =
            Bundle().apply {
                putInt(Protocol.KEY_PROTOCOL, Protocol.VERSION)
                putString(
                    Protocol.KEY_STATUS,
                    if (isAccessGranted()) Protocol.STATUS_READY else Protocol.STATUS_ACCESS_NOT_GRANTED,
                )
                putParcelableArray(Protocol.KEY_CANDIDATES, list.map { it.toBundle() }.toTypedArray())
            }
        deliver(client, Protocol.MSG_CANDIDATES, data)
    }

    /**
     * Hands the app the action that opens [chatId], when the notification has
     * one. Only a conversation this app registered for is answered: the
     * action is LINE's own and is not handed out for any other chat.
     */
    private fun sendOpenTarget(client: Messenger, chatId: String?) {
        val watched = chatId != null && clients[client]?.chatIds?.contains(chatId) == true
        val data =
            Bundle().apply {
                putInt(Protocol.KEY_PROTOCOL, Protocol.VERSION)
                putString(Protocol.KEY_CHAT_ID, chatId)
                if (watched) Runtime.intents.forChat(chatId!!)?.let { putParcelable(Protocol.KEY_OPEN_INTENT, it) }
            }
        deliver(client, Protocol.MSG_OPEN_TARGET, data)
    }

    private fun deliver(client: Messenger, what: Int, data: Bundle) {
        try {
            client.send(Message.obtain(null, what).apply { this.data = data })
        } catch (_: RemoteException) {
            clients.remove(client)
        }
    }

    /** Same signing certificate as this add-on (the main app is signed with the same key). */
    private fun isTrustedSender(uid: Int): Boolean =
        uid == Process.myUid() ||
            packageManager.checkSignatures(Process.myUid(), uid) == PackageManager.SIGNATURE_MATCH

    private fun isAccessGranted(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return enabled?.contains(packageName) == true
    }

    /** Access is on but the system has not (re)connected the listener, e.g. after an update. */
    private fun requestRebindIfNeeded() {
        if (isAccessGranted() && !Runtime.listenerConnected) {
            NotificationListenerService.requestRebind(ComponentName(this, ListenerService::class.java))
        }
    }

    private fun ConversationRow.toBundle() =
        Bundle().apply {
            putString(Protocol.ROW_CHAT_ID, chatId)
            putString(Protocol.ROW_TITLE, title)
            putInt(Protocol.ROW_COUNT, count)
            putBoolean(Protocol.ROW_COUNT_IS_LOWER_BOUND, countIsLowerBound)
            putString(Protocol.ROW_LATEST_SENDER, latestSender)
            putString(Protocol.ROW_LATEST_TEXT, latestText)
            if (latestAtMs != null) putLong(Protocol.ROW_LATEST_AT_MS, latestAtMs)
            putParcelableArray(Protocol.ROW_MESSAGES, messages.map { it.toBundle() }.toTypedArray())
        }

    private fun StoredMessage.toBundle() =
        Bundle().apply {
            putString(Protocol.MESSAGE_SENDER, sender)
            putString(Protocol.MESSAGE_TEXT, text)
            putLong(Protocol.MESSAGE_AT_MS, atMs)
        }

    private fun Candidate.toBundle() =
        Bundle().apply {
            putString(Protocol.ROW_CHAT_ID, chatId)
            putString(Protocol.ROW_TITLE, title)
            putInt(Protocol.ROW_COUNT, count)
        }
}
