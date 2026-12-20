package com.iq3run.session_timer.addon.line

/**
 * What opens each LINE conversation: the "open this chat" action a LINE
 * notification carries (a `PendingIntent` in practice). Kept per notification,
 * in memory only, and dropped when the notification goes away, so nothing
 * outlives what the system itself still shows. Generic so it can be tested
 * without Android.
 */
class IntentBook<T : Any>(private val maxEntries: Int = DEFAULT_MAX_ENTRIES) {
    private class Entry<T>(val chatId: String, val value: T)

    // Insertion order: the entry put last is the newest.
    private val byKey = LinkedHashMap<String, Entry<T>>()

    @Synchronized
    fun put(notificationKey: String, chatId: String, value: T) {
        // A repost moves the entry to the end, so it counts as the newest.
        byKey.remove(notificationKey)
        byKey[notificationKey] = Entry(chatId, value)
        while (byKey.size > maxEntries) {
            val oldest = byKey.keys.first()
            byKey.remove(oldest)
        }
    }

    @Synchronized
    fun remove(notificationKey: String) {
        byKey.remove(notificationKey)
    }

    @Synchronized
    fun clear() = byKey.clear()

    /** The newest action for [chatId], or null when no notification is showing for it. */
    @Synchronized
    fun forChat(chatId: String): T? = byKey.values.lastOrNull { it.chatId == chatId }?.value

    @Synchronized
    fun size(): Int = byKey.size

    companion object {
        /** LINE shows one notification per chat; this only bounds a misbehaving flood. */
        const val DEFAULT_MAX_ENTRIES = 100
    }
}
