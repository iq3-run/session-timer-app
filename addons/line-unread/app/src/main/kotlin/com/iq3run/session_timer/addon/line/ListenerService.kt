package com.iq3run.session_timer.addon.line

import android.app.Notification
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Feeds LINE's notifications into [Runtime.tracker]. It only observes: it
 * never cancels or changes a notification, and nothing is stored or sent
 * anywhere but to a bound, signature-checked [PanelService] client.
 */
class ListenerService : NotificationListenerService() {
    override fun onListenerConnected() {
        Runtime.listenerConnected = true
        val now = System.currentTimeMillis()
        // Notifications posted before the listener connected.
        for (sbn in activeSafely()) {
            toEvent(sbn, fromSnapshot = true)?.let {
                Runtime.tracker.onPosted(it, now)
                rememberOpener(sbn, it)
            }
        }
        Runtime.changed()
    }

    override fun onListenerDisconnected() {
        Runtime.listenerConnected = false
        // Without the listener the counts would go stale; start over on reconnect.
        Runtime.tracker.clear()
        Runtime.intents.clear()
        Runtime.changed()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val event = toEvent(sbn, fromSnapshot = false) ?: return
        Runtime.tracker.onPosted(event, System.currentTimeMillis())
        rememberOpener(sbn, event)
        Runtime.changed()
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        if (sbn.packageName != LINE_PACKAGE) return
        Runtime.tracker.onRemoved(sbn.key, System.currentTimeMillis())
        Runtime.intents.remove(sbn.key)
        Runtime.changed()
    }

    /** The notification's own "open this chat" action, kept so the panel can use it. */
    private fun rememberOpener(sbn: StatusBarNotification, event: NotificationEvent) {
        val opener = sbn.notification.contentIntent
        if (opener == null) Runtime.intents.remove(sbn.key) else Runtime.intents.put(sbn.key, event.chatId, opener)
    }

    /** The system can refuse this while unbound or right after access is revoked. */
    private fun activeSafely(): List<StatusBarNotification> =
        try {
            activeNotifications.orEmpty().toList()
        } catch (_: RuntimeException) {
            emptyList()
        }

    companion object {
        const val LINE_PACKAGE = "jp.naver.line.android"

        private const val CHAT_ID_EXTRA = "line.chat.id"
        private const val MESSAGE_ID_EXTRA = "line.message.id"

        fun toEvent(sbn: StatusBarNotification, fromSnapshot: Boolean): NotificationEvent? {
            if (sbn.packageName != LINE_PACKAGE) return null
            val n = sbn.notification
            // The "N messages from M chats" bundle; the per-chat ones carry the data.
            if ((n.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return null
            val extras: Bundle = n.extras
            val conversationTitle = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString()
            val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()
            val name = conversationTitle?.takeIf { it.isNotBlank() } ?: subText?.takeIf { it.isNotBlank() }
            val chatId = extras.get(CHAT_ID_EXTRA)?.toString()?.takeIf { it.isNotBlank() } ?: name ?: sbn.key
            val listed = messagesOf(extras)
            val messages = MessageSummary.of(listed.map { it.sender to it.text })
            val fallbackText = messages.lastText ?: extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
            return NotificationEvent(
                key = sbn.key,
                chatId = chatId,
                title = name,
                sender = messages.lastSender,
                // A sticker or image has no text of its own; the notification's own line stands in.
                text = fallbackText,
                messageId = extras.get(MESSAGE_ID_EXTRA)?.toString()?.takeIf { it.isNotBlank() },
                messagesInNotification = messages.count,
                postedAtMs = sbn.postTime,
                fromSnapshot = fromSnapshot,
                // The newest entry stands in for its missing text the same way.
                messages = listed.mapIndexed { i, m ->
                    if (i == listed.lastIndex && m.text == null) m.copy(text = fallbackText) else m
                },
            )
        }

        @Suppress("DEPRECATION")
        private fun messagesOf(extras: Bundle): List<EventMessage> {
            val raw = extras.getParcelableArray(Notification.EXTRA_MESSAGES) ?: return emptyList()
            // Every message Bundle counts, whether or not it has text.
            return raw.mapNotNull { item ->
                val bundle = item as? Bundle ?: return@mapNotNull null
                EventMessage(
                    sender = bundle.getCharSequence("sender")?.toString(),
                    text = bundle.getCharSequence("text")?.toString(),
                    atMs = if (bundle.containsKey("time")) bundle.getLong("time").takeIf { it > 0 } else null,
                )
            }
        }
    }
}
