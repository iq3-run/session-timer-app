package com.iq3run.session_timer.addon.probe

import android.app.Notification
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Reads the notifications the system posts and records the ones that match
 * [NotificationLog.packageFilter]. It only observes: it never cancels or
 * changes a notification, and nothing leaves the device.
 */
class ProbeListenerService : NotificationListenerService() {
    override fun onListenerConnected() {
        instance = this
        record("connected", null, null)
        // Notifications posted before the listener connected.
        for (sbn in safeActiveNotifications()) record("active", sbn, null)
    }

    override fun onListenerDisconnected() {
        if (instance === this) instance = null
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        record("posted", sbn, null)
    }

    override fun onNotificationRemoved(
        sbn: StatusBarNotification,
        rankingMap: RankingMap,
        reason: Int,
    ) {
        record("removed", sbn, reasonName(reason))
    }

    /** The system can refuse this while unbound or right after access is revoked. */
    fun safeActiveNotifications(): List<StatusBarNotification> =
        try {
            activeNotifications.orEmpty().toList()
        } catch (_: RuntimeException) {
            emptyList()
        }

    private fun record(kind: String, sbn: StatusBarNotification?, reason: String?) {
        if (sbn == null) {
            NotificationLog.add(
                LogEntry(
                    atMs = System.currentTimeMillis(),
                    kind = kind,
                    pkg = packageName,
                    key = "",
                    conversationTitle = null,
                    isGroupConversation = null,
                    title = null,
                    text = null,
                    bigText = null,
                    subText = null,
                    isGroupSummary = false,
                    category = null,
                    channelId = null,
                    messages = emptyList(),
                    reason = null,
                    extraKeys = "",
                ),
            )
            return
        }
        if (!NotificationLog.accepts(sbn.packageName)) return
        NotificationLog.add(toEntry(kind, sbn, reason))
    }

    companion object {
        /** The connected service, so the screen can ask for what is showing now. */
        @Volatile
        var instance: ProbeListenerService? = null

        /** `Notification.EXTRA_CONVERSATION_UNREAD_MESSAGE_COUNT`, spelled out so it needs no API level. */
        private const val UNREAD_EXTRA = "android.conversationUnreadMessageCount"

        fun toEntry(kind: String, sbn: StatusBarNotification, reason: String?): LogEntry {
            val n = sbn.notification
            val extras: Bundle = n.extras
            return LogEntry(
                // When it was posted, so "latest" is right for notifications that
                // were already showing; a removal happens now.
                atMs = if (kind == "removed") System.currentTimeMillis() else sbn.postTime,
                kind = kind,
                pkg = sbn.packageName,
                key = sbn.key,
                conversationTitle = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString(),
                isGroupConversation =
                    if (extras.containsKey(Notification.EXTRA_IS_GROUP_CONVERSATION)) {
                        extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION)
                    } else {
                        null
                    },
                title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
                text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString(),
                bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString(),
                subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString(),
                isGroupSummary = (n.flags and Notification.FLAG_GROUP_SUMMARY) != 0,
                category = n.category,
                channelId = n.channelId,
                messages = messagesOf(extras),
                reason = reason,
                extraKeys = extras.keySet().sorted().joinToString(","),
                unreadExtra = (extras.get(UNREAD_EXTRA) as? Number)?.toInt(),
                chatId = extras.get("line.chat.id")?.toString(),
                lineMessageId = extras.get("line.message.id")?.toString(),
            )
        }

        @Suppress("DEPRECATION")
        private fun messagesOf(extras: Bundle): List<String> {
            val raw = extras.getParcelableArray(Notification.EXTRA_MESSAGES) ?: return emptyList()
            return raw.mapNotNull { item ->
                val bundle = item as? Bundle ?: return@mapNotNull null
                val text = bundle.getCharSequence("text")?.toString() ?: return@mapNotNull null
                val sender = bundle.getCharSequence("sender")?.toString()
                if (sender.isNullOrEmpty()) text else "$sender: $text"
            }
        }

        private fun reasonName(reason: Int): String =
            when (reason) {
                1 -> "CLICK（タップして開いた）"
                2 -> "CANCEL（スワイプで消した）"
                3 -> "CANCEL_ALL（全て消去）"
                4 -> "ERROR"
                5 -> "PACKAGE_CHANGED"
                6 -> "USER_STOPPED"
                7 -> "PACKAGE_BANNED"
                8 -> "APP_CANCEL（アプリが取り消した）"
                9 -> "APP_CANCEL_ALL"
                10 -> "LISTENER_CANCEL"
                11 -> "LISTENER_CANCEL_ALL"
                12 -> "GROUP_SUMMARY_CANCELED"
                13 -> "GROUP_OPTIMIZATION"
                14 -> "PACKAGE_SUSPENDED"
                15 -> "PROFILE_TURNED_OFF"
                16 -> "UNAUTOBUNDLED"
                17 -> "CHANNEL_BANNED"
                18 -> "SNOOZED"
                19 -> "TIMEOUT"
                else -> "reason=$reason"
            }
    }
}
