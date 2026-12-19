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
