package com.iq3run.session_timer.addon.probe

import android.os.Handler
import android.os.Looper

/** One notification event, reduced to the fields the probe wants to inspect. */
data class LogEntry(
    val atMs: Long,
    /** posted / removed / active (found when the listener connected) / connected. */
    val kind: String,
    val pkg: String,
    val key: String,
    /** `EXTRA_CONVERSATION_TITLE`: the group name, when the app sets it. */
    val conversationTitle: String?,
    val isGroupConversation: Boolean?,
    val title: String?,
    val text: String?,
    val bigText: String?,
    val subText: String?,
    val isGroupSummary: Boolean,
    val category: String?,
    val channelId: String?,
    /** `EXTRA_MESSAGES` (MessagingStyle): "sender: text" per message. */
    val messages: List<String>,
    /** Why a notification was removed (only for `removed`). */
    val reason: String?,
    val extraKeys: String,
    /** `android.conversationUnreadMessageCount`: what the app says is unread in this conversation. */
    val unreadExtra: Int? = null,
    /** LINE's own `line.chat.id` (a stable id for the conversation), if present. */
    val chatId: String? = null,
    /** LINE's `line.message.id`, if present. */
    val lineMessageId: String? = null,
)

/**
 * Everything the probe has seen, **in memory only**. Nothing is written to
 * disk, so it is all gone when the process ends — the same rule the real
 * add-on is meant to follow (issue 132).
 */
object NotificationLog {
    private const val MAX_ENTRIES = 300

    private val entries = ArrayDeque<LogEntry>()
    private val main = Handler(Looper.getMainLooper())

    /** Set by the screen while it is visible; called on the main thread. */
    @Volatile
    var onChanged: (() -> Unit)? = null

    /** `null` means every app; otherwise only this package is recorded. */
    @Volatile
    var packageFilter: String? = LINE_PACKAGE

    /** The group name typed on the screen; kept here so a rotation doesn't lose it. */
    @Volatile
    var groupFilter: String = ""

    fun accepts(pkg: String): Boolean {
        val filter = packageFilter ?: return true
        return pkg == filter
    }

    fun add(entry: LogEntry) {
        synchronized(entries) {
            entries.addFirst(entry)
            while (entries.size > MAX_ENTRIES) entries.removeLast()
        }
        UnreadCounter.onEntry(entry)
        notifyChanged()
    }

    fun snapshot(): List<LogEntry> = synchronized(entries) { entries.toList() }

    fun clear() {
        synchronized(entries) { entries.clear() }
        notifyChanged()
    }

    private fun notifyChanged() {
        val callback = onChanged ?: return
        main.post { callback() }
    }

    const val LINE_PACKAGE = "jp.naver.line.android"
}

/**
 * Counts the messages that arrived in each LINE conversation since its
 * notification was last cleared. LINE keeps the unread count in the
 * notification at 0, so the count is built here from what is seen: each new
 * message re-posts the conversation's notification, with a new
 * `line.message.id`. In memory only, like the log.
 *
 * A notification that goes away and comes straight back (the app replacing
 * it) is not a reset; one that stays gone is (read in the app, tapped, or
 * swiped away).
 */
object UnreadCounter {
    private const val RESET_DELAY_MS = 1500L

    private val handler = Handler(Looper.getMainLooper())
    private val seen = HashMap<String, LinkedHashSet<String>>()
    private val chatOfKey = HashMap<String, String>()
    private val lastPostedAt = HashMap<String, Long>()

    /** The id a conversation is counted under. */
    fun chatOf(e: LogEntry): String = e.chatId ?: e.conversationTitle ?: e.key

    @Synchronized
    fun onEntry(e: LogEntry) {
        if (e.pkg != NotificationLog.LINE_PACKAGE || e.isGroupSummary || e.key.isEmpty()) return
        when (e.kind) {
            "posted", "active" -> {
                val chat = chatOf(e)
                chatOfKey[e.key] = chat
                lastPostedAt[chat] = System.currentTimeMillis()
                // Without a message id, count the post itself.
                seen.getOrPut(chat) { LinkedHashSet() }.add(e.lineMessageId ?: "t${e.atMs}")
            }
            "removed" -> {
                val chat = chatOfKey[e.key] ?: return
                val removedAt = System.currentTimeMillis()
                handler.postDelayed({ reset(chat, removedAt) }, RESET_DELAY_MS)
            }
        }
    }

    @Synchronized
    private fun reset(chat: String, removedAt: Long) {
        if ((lastPostedAt[chat] ?: 0L) <= removedAt) seen.remove(chat)
    }

    @Synchronized
    fun count(chat: String): Int = seen[chat]?.size ?: 0
}
