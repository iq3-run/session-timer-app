package com.iq3run.session_timer.addon.line

/** One message inside a notification (the notification carries a short list of them). */
data class EventMessage(val sender: String?, val text: String?, val atMs: Long? = null)

/** What the listener service reads from one LINE notification. */
data class NotificationEvent(
    /** The system's key for the notification. */
    val key: String,
    /** The conversation this belongs to (LINE's chat id when present). */
    val chatId: String,
    /** The group's display name, when known. */
    val title: String?,
    val sender: String?,
    val text: String?,
    /** LINE's id of the newest message in the notification (`line.message.id`). */
    val messageId: String?,
    /** How many messages the notification itself carries. */
    val messagesInNotification: Int,
    val postedAtMs: Long,
    /** True for a notification that was already showing when the listener connected. */
    val fromSnapshot: Boolean,
    /**
     * The messages the notification carries, oldest first, when it lists them.
     * Empty when it does not: then [sender] and [text] stand for the one message.
     */
    val messages: List<EventMessage> = emptyList(),
)

/**
 * One watched conversation as the panel shows it. [latestSender] and
 * [latestText] are set only when the caller asked for the body.
 */
data class ConversationRow(
    val chatId: String,
    /** Null when this conversation has not been seen since the add-on started. */
    val title: String?,
    val count: Int,
    /** True when messages from before the add-on saw the conversation may be missing. */
    val countIsLowerBound: Boolean,
    val latestSender: String?,
    val latestText: String?,
    val latestAtMs: Long?,
    /** The newest messages, oldest first. Empty unless the caller asked for the body. */
    val messages: List<StoredMessage> = emptyList(),
)

/** One message as the panel shows it. */
data class StoredMessage(val sender: String?, val text: String?, val atMs: Long)

/** A conversation the user can choose to watch. */
data class Candidate(val chatId: String, val title: String?, val count: Int)

/**
 * Counts the messages that arrived in each LINE conversation since its
 * notification last disappeared.
 *
 * LINE keeps one notification per conversation and does not report an unread
 * count (`android.conversationUnreadMessageCount` is always 0), so the count
 * is built from what arrives: distinct `line.message.id` values, floored by
 * the number of messages the notification itself carries. When the
 * notification goes away and does not come back within [graceMs], the
 * conversation is taken as read (or dismissed) and starts again from 0. LINE
 * replaces a notification by removing and re-posting it, which is why the
 * grace period exists.
 *
 * Everything is in memory. Time is passed in, and a reset is applied lazily,
 * so there is no timer here and the class is easy to test.
 */
class ConversationTracker(
    private val graceMs: Long = DEFAULT_GRACE_MS,
    private val maxConversations: Int = DEFAULT_MAX_CONVERSATIONS,
    private val maxSeenIds: Int = DEFAULT_MAX_SEEN_IDS,
    private val maxMessages: Int = Protocol.MAX_MESSAGES,
    private val maxTextChars: Int = Protocol.MAX_TEXT_CHARS,
) {
    private class Conversation(val chatId: String) {
        var title: String? = null
        var arrived = 0
        var lowerBound = false
        val seenIds = LinkedHashSet<String>()
        val keys = HashSet<String>()
        var notificationFloor = 0
        var latestSender: String? = null
        var latestText: String? = null
        var latestAtMs: Long? = null
        val messages = ArrayDeque<StoredMessage>()
        var lastSeenAtMs = 0L

        /** The last message that was counted, to spot a burst of identical ones. */
        var countedSender: String? = null
        var countedText: String? = null
        var countedAtMs: Long? = null

        /** When the last notification went away; null while one is showing. */
        var removedAtMs: Long? = null

        val isFresh: Boolean get() = arrived == 0 && seenIds.isEmpty()

        fun clearMessages() {
            arrived = 0
            lowerBound = false
            seenIds.clear()
            notificationFloor = 0
            latestSender = null
            latestText = null
            latestAtMs = null
            countedSender = null
            countedText = null
            countedAtMs = null
            messages.clear()
            removedAtMs = null
        }

        fun count(): Int {
            val base = maxOf(arrived, notificationFloor)
            return if (keys.isNotEmpty() || removedAtMs != null) maxOf(base, 1) else base
        }
    }

    private val conversations = LinkedHashMap<String, Conversation>()
    private val chatOfKey = HashMap<String, String>()

    @Synchronized
    fun onPosted(event: NotificationEvent, nowMs: Long) {
        settle(nowMs)
        val conv = conversations.getOrPut(event.chatId) { Conversation(event.chatId) }
        if (!event.title.isNullOrBlank()) conv.title = event.title
        conv.lastSeenAtMs = maxOf(conv.lastSeenAtMs, nowMs)
        conv.removedAtMs = null
        // The same notification can show up under another conversation id (the
        // name changed, the id was missing once). Release it from the old one.
        val previous = chatOfKey.put(event.key, event.chatId)
        if (previous != null && previous != event.chatId) {
            conversations[previous]?.let { old ->
                old.keys.remove(event.key)
                if (old.keys.isEmpty() && old.removedAtMs == null) old.removedAtMs = nowMs
            }
        }
        conv.keys.add(event.key)

        if (conv.isFresh && event.fromSnapshot) conv.lowerBound = true
        conv.notificationFloor = event.messagesInNotification

        val isNewMessage =
            when {
                event.messageId != null -> {
                    val added = conv.seenIds.add(event.messageId)
                    if (added) trimSeenIds(conv)
                    added
                }
                // No id: a live post is a message, a snapshot only proves one exists.
                event.fromSnapshot -> conv.arrived == 0
                else -> true
            }
        // Several photos sent together arrive as separate messages (each with its
        // own id) that say the same thing a moment apart. They are one to the
        // reader, so a live message that repeats the one just counted, within
        // [BURST_MS] of it, is folded into it: it is not counted or kept again.
        val inBurst =
            isNewMessage && event.messageId != null && !event.fromSnapshot && continuesBurst(conv, event)
        if (inBurst) conv.countedAtMs = event.postedAtMs
        if (isNewMessage && !inBurst) {
            conv.arrived += 1
            conv.countedSender = event.sender
            conv.countedText = event.text
            conv.countedAtMs = event.postedAtMs
            val latestAt = conv.latestAtMs
            if (latestAt == null || event.postedAtMs >= latestAt) {
                conv.latestSender = event.sender
                conv.latestText = event.text
                conv.latestAtMs = event.postedAtMs
            }
            remember(conv, event)
        }
        // The notification carries more messages than were counted: some came before.
        if (conv.notificationFloor > conv.arrived) conv.lowerBound = true
        evictIfNeeded()
    }

    private fun continuesBurst(conv: Conversation, event: NotificationEvent): Boolean {
        val at = conv.countedAtMs ?: return false
        if (event.sender == null && event.text == null) return false
        return event.sender == conv.countedSender &&
            event.text == conv.countedText &&
            event.postedAtMs - at in 0 until BURST_MS
    }

    @Synchronized
    fun onRemoved(key: String, nowMs: Long) {
        settle(nowMs)
        val chatId = chatOfKey.remove(key) ?: return
        val conv = conversations[chatId] ?: return
        conv.keys.remove(key)
        if (conv.keys.isEmpty()) conv.removedAtMs = nowMs
    }

    /**
     * One row per watched conversation, in the order given. With [includeBody],
     * a row carries up to [messageLimit] of its newest messages (at least 1).
     */
    @Synchronized
    fun rows(
        chatIds: List<String>,
        includeBody: Boolean,
        nowMs: Long,
        messageLimit: Int = 1,
    ): List<ConversationRow> {
        settle(nowMs)
        return chatIds.map { id ->
            val conv = conversations[id]
            if (conv == null) {
                ConversationRow(id, null, 0, false, null, null, null)
            } else {
                val count = conv.count()
                ConversationRow(
                    chatId = id,
                    title = conv.title,
                    count = count,
                    countIsLowerBound = count > 0 && conv.lowerBound,
                    latestSender = if (count > 0 && includeBody) conv.latestSender else null,
                    latestText = if (count > 0 && includeBody) cut(conv.latestText) else null,
                    latestAtMs = if (count > 0) conv.latestAtMs else null,
                    messages =
                        if (count > 0 && includeBody) {
                            conv.messages.toList().takeLast(messageLimit.coerceIn(1, maxMessages))
                        } else {
                            emptyList()
                        },
                )
            }
        }
    }

    /** Conversations seen since the add-on started, newest first. */
    @Synchronized
    fun candidates(nowMs: Long): List<Candidate> {
        settle(nowMs)
        return conversations.values
            .sortedByDescending { it.lastSeenAtMs }
            .map { Candidate(it.chatId, it.title, it.count()) }
    }

    /**
     * When [rows] next changes without a new event, or null if it will not.
     * Read-only; a time at or before now means a reset is already due.
     */
    @Synchronized
    fun nextChangeAt(): Long? {
        return conversations.values.mapNotNull { c -> c.removedAtMs?.let { it + graceMs } }.minOrNull()
    }

    /** Applies any reset that is due, whatever else the caller reads. */
    @Synchronized
    fun expire(nowMs: Long) = settle(nowMs)

    /** Forgets everything, e.g. when the listener is disconnected. */
    @Synchronized
    fun clear() {
        conversations.clear()
        chatOfKey.clear()
    }

    private fun settle(nowMs: Long) {
        for (conv in conversations.values) {
            val removedAt = conv.removedAtMs ?: continue
            if (nowMs - removedAt >= graceMs) conv.clearMessages()
        }
    }

    /**
     * Keeps the messages of [event] for the panel, in memory only, within the
     * size limits. A notification lists its recent messages, so the ones
     * already kept are not added again: the notification's list is matched
     * against the end of what is kept, and only what follows the match is new.
     * A message with neither a sender nor a text has nothing to show: it still
     * counts, but is not kept. (The listener falls back to the notification's
     * own line, so a sticker or an image normally has one.)
     */
    private fun remember(conv: Conversation, event: NotificationEvent) {
        val listed =
            event.messages.ifEmpty { listOf(EventMessage(event.sender, event.text, event.postedAtMs)) }
        val incoming =
            listed
                .filter { it.sender != null || it.text != null }
                .map { StoredMessage(it.sender, cut(it.text), it.atMs ?: event.postedAtMs) }
        if (incoming.isEmpty()) return

        val kept = conv.messages
        var overlap = minOf(kept.size, incoming.size)
        while (overlap > 0 && !endsWithPrefix(kept, incoming, overlap)) overlap -= 1
        val fresh = incoming.drop(overlap)
        if (fresh.isNotEmpty()) {
            fresh.forEach { kept.addLast(it) }
        } else if (event.messageId != null) {
            // A message with a new id that looks like the one before it ("はい"
            // twice) is still a new message.
            kept.addLast(incoming.last())
        }
        while (kept.size > maxMessages) kept.removeFirst()
    }

    /** Whether the last [n] of [kept] say the same as the first [n] of [incoming]. */
    private fun endsWithPrefix(kept: ArrayDeque<StoredMessage>, incoming: List<StoredMessage>, n: Int): Boolean {
        val offset = kept.size - n
        for (i in 0 until n) {
            val a = kept[offset + i]
            val b = incoming[i]
            if (a.sender != b.sender || a.text != b.text) return false
        }
        return true
    }

    /** [text] cut to [maxTextChars], without leaving half of a surrogate pair. */
    private fun cut(text: String?): String? {
        if (text == null || text.length <= maxTextChars) return text
        var end = maxTextChars
        if (end > 0 && Character.isHighSurrogate(text[end - 1])) end -= 1
        return text.substring(0, end)
    }

    private fun trimSeenIds(conv: Conversation) {
        while (conv.seenIds.size > maxSeenIds) {
            val it = conv.seenIds.iterator()
            it.next()
            it.remove()
        }
    }

    private fun evictIfNeeded() {
        while (conversations.size > maxConversations) {
            val victim =
                conversations.values
                    .filter { it.keys.isEmpty() }
                    .minByOrNull { it.lastSeenAtMs }
                    ?: return
            conversations.remove(victim.chatId)
        }
    }

    companion object {
        const val DEFAULT_GRACE_MS = 1500L

        /**
         * A repeat of the last message (same sender and text) this soon after it
         * is part of the same burst, e.g. several photos sent at once.
         */
        const val BURST_MS = 1000L
        const val DEFAULT_MAX_CONVERSATIONS = 200
        const val DEFAULT_MAX_SEEN_IDS = 500
    }
}
