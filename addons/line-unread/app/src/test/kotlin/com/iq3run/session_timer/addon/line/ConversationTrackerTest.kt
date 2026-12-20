package com.iq3run.session_timer.addon.line

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ConversationTrackerTest {
    private val grace = 1500L

    private fun tracker(max: Int = 200) = ConversationTracker(graceMs = grace, maxConversations = max)

    private fun event(
        chat: String = "chat-a",
        id: String? = "m1",
        key: String = "key-$chat",
        title: String? = "グループA",
        sender: String? = "送信者",
        text: String? = "本文",
        inNotification: Int = 1,
        at: Long = 1000,
        snapshot: Boolean = false,
    ) = NotificationEvent(key, chat, title, sender, text, id, inNotification, at, snapshot)

    private fun TrackerRow(t: ConversationTracker, now: Long, chat: String = "chat-a", body: Boolean = true) =
        t.rows(listOf(chat), body, now).single()

    @Test
    fun `one message is counted once`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        val row = TrackerRow(t, 1000)
        assertEquals(1, row.count)
        assertFalse(row.countIsLowerBound)
        assertEquals("グループA", row.title)
    }

    @Test
    fun `distinct message ids add up and a repost of the same id does not`() {
        val t = tracker()
        t.onPosted(event(id = "m1"), 1000)
        t.onPosted(event(id = "m2", inNotification = 2), 2000)
        t.onPosted(event(id = "m3", inNotification = 3), 3000)
        t.onPosted(event(id = "m3", inNotification = 3), 3100)
        assertEquals(3, TrackerRow(t, 3200).count)
    }

    @Test
    fun `identical messages in quick succession count as one`() {
        val t = tracker()
        val photo = "送信者が写真を送信しました"
        t.onPosted(event(id = "m1", text = photo, at = 5000), 5000)
        t.onPosted(event(id = "m2", text = photo, at = 5100), 5100)
        t.onPosted(event(id = "m3", text = photo, at = 5200), 5200)
        // Reposts of an id already seen change nothing.
        t.onPosted(event(id = "m3", text = photo, at = 5250), 5250)
        val row = TrackerRow(t, 5300)
        assertEquals(1, row.count)
        assertEquals(1, row.messages.size)
        assertEquals(photo, row.latestText)
    }

    @Test
    fun `the photo burst seen on a real device counts as one`() {
        // Same chat, all within one second: each notification lists one message
        // (messages(1件)), and ids repeat as LINE posts and re-posts the notification.
        val t = tracker()
        val photo = "送信者が写真を送信しました"
        val ids = listOf("456434", "248699", "248699", "248699", "932274", "932274")
        ids.forEachIndexed { i, id ->
            val at = 5000L + i * 10
            t.onPosted(event(id = id, text = photo, inNotification = 1, at = at), at)
        }
        val row = TrackerRow(t, 5100)
        assertEquals(1, row.count)
        assertFalse(row.countIsLowerBound)
    }

    @Test
    fun `a long burst keeps folding while each one follows the last`() {
        val t = tracker()
        for (i in 0 until 6) t.onPosted(event(id = "m$i", text = "写真", at = 5000L + i * 600), 5000L + i * 600)
        assertEquals(1, TrackerRow(t, 9000).count)
    }

    @Test
    fun `the same text after the burst window is a new message`() {
        val t = tracker()
        t.onPosted(event(id = "m1", text = "はい", at = 5000), 5000)
        t.onPosted(event(id = "m2", text = "はい", at = 6000), 6000)
        assertEquals(2, TrackerRow(t, 6100).count)
    }

    @Test
    fun `different text or another sender in quick succession is not folded`() {
        val t = tracker()
        t.onPosted(event(id = "m1", text = "写真", at = 5000), 5000)
        t.onPosted(event(id = "m2", text = "写真", sender = "別の人", at = 5100), 5100)
        t.onPosted(event(id = "m3", text = "動画", sender = "別の人", at = 5200), 5200)
        assertEquals(3, TrackerRow(t, 5300).count)
    }

    @Test
    fun `a burst that follows a reset starts a new message`() {
        val t = tracker()
        t.onPosted(event(id = "m1", text = "写真", at = 1000), 1000)
        t.onRemoved("key-chat-a", 1100)
        assertEquals(0, TrackerRow(t, 1100 + grace).count)
        t.onPosted(event(id = "m2", text = "写真", at = 1100 + grace + 10), 1100 + grace + 10)
        assertEquals(1, TrackerRow(t, 1100 + grace + 20).count)
    }

    @Test
    fun `a replacement within the grace period keeps the count`() {
        val t = tracker()
        t.onPosted(event(id = "m1"), 1000)
        t.onPosted(event(id = "m2", inNotification = 2), 2000)
        t.onRemoved("key-chat-a", 3000)
        // Still counted while a replacement may be coming.
        assertEquals(2, TrackerRow(t, 3000 + grace - 1).count)
        t.onPosted(event(id = "m3", inNotification = 3), 3000 + grace - 1)
        assertEquals(3, TrackerRow(t, 5000).count)
    }

    @Test
    fun `no replacement after the grace period resets to zero and drops the lower bound`() {
        val t = tracker()
        t.onPosted(event(id = "m1", snapshot = true), 1000)
        assertTrue(TrackerRow(t, 1000).countIsLowerBound)
        t.onRemoved("key-chat-a", 2000)
        val row = TrackerRow(t, 2000 + grace)
        assertEquals(0, row.count)
        assertNull(row.latestText)
        assertNull(row.latestSender)
        assertNull(row.latestAtMs)
        assertFalse(row.countIsLowerBound)
    }

    @Test
    fun `a reset forgets the latest message, so an older post can become the latest`() {
        val t = tracker()
        t.onPosted(event(id = "m1", text = "前", at = 5000), 5000)
        t.onRemoved("key-chat-a", 5100)
        // After the reset, a post stamped earlier than the forgotten one is accepted.
        t.onPosted(event(id = "m2", text = "後", at = 1000), 9000)
        assertEquals("後", TrackerRow(t, 9000).latestText)
        assertFalse(TrackerRow(t, 9000).countIsLowerBound)
    }

    @Test
    fun `counting starts again after a reset`() {
        val t = tracker()
        t.onPosted(event(id = "m1"), 1000)
        t.onRemoved("key-chat-a", 2000)
        t.onPosted(event(id = "m2", at = 9000), 9000)
        assertEquals(1, TrackerRow(t, 9000).count)
    }

    @Test
    fun `the notification's own message count is a floor and marks the count as a lower bound`() {
        val t = tracker()
        // The add-on missed the earlier messages: this notification already carries 4.
        t.onPosted(event(id = "m9", inNotification = 4), 1000)
        val row = TrackerRow(t, 1000)
        assertEquals(4, row.count)
        assertTrue(row.countIsLowerBound)
    }

    @Test
    fun `the lower bound appears when a later notification carries more messages than were counted`() {
        val t = tracker()
        t.onPosted(event(id = "m1", at = 1000), 1000)
        t.onPosted(event(id = "m2", inNotification = 2, at = 2000), 2000)
        assertFalse(TrackerRow(t, 2000).countIsLowerBound)
        // The notification now holds 5 messages but only 3 were counted.
        t.onPosted(event(id = "m3", inNotification = 5, at = 3000), 3000)
        val row = TrackerRow(t, 3000)
        assertEquals(5, row.count)
        assertTrue(row.countIsLowerBound)
        // It stays a lower bound as more arrive.
        t.onPosted(event(id = "m4", inNotification = 6, at = 4000), 4000)
        assertTrue(TrackerRow(t, 4000).countIsLowerBound)
    }

    @Test
    fun `a notification that was already showing is a lower bound`() {
        val t = tracker()
        t.onPosted(event(id = "m1", snapshot = true), 1000)
        val row = TrackerRow(t, 1000)
        assertEquals(1, row.count)
        assertTrue(row.countIsLowerBound)
    }

    @Test
    fun `a snapshot repeating an id already counted is not counted again`() {
        val t = tracker()
        t.onPosted(event(id = "m1"), 1000)
        t.onPosted(event(id = "m1", snapshot = true), 1100)
        assertEquals(1, TrackerRow(t, 1200).count)
    }

    @Test
    fun `without a message id a live post counts and a snapshot only proves one exists`() {
        val t = tracker()
        t.onPosted(event(id = null, snapshot = true), 1000)
        t.onPosted(event(id = null, snapshot = true), 1100)
        assertEquals(1, TrackerRow(t, 1200).count)
        t.onPosted(event(id = null), 1300)
        assertEquals(2, TrackerRow(t, 1400).count)
    }

    @Test
    fun `conversations are independent`() {
        val t = tracker()
        t.onPosted(event(chat = "chat-a", id = "a1"), 1000)
        t.onPosted(event(chat = "chat-b", id = "b1", title = "グループB"), 1000)
        t.onPosted(event(chat = "chat-b", id = "b2", title = "グループB", inNotification = 2), 1100)
        t.onRemoved("key-chat-a", 1200)
        val rows = t.rows(listOf("chat-a", "chat-b"), true, 1200 + grace)
        assertEquals(0, rows[0].count)
        assertEquals(2, rows[1].count)
    }

    @Test
    fun `a watched conversation never seen has no title and zero`() {
        val t = tracker()
        val row = TrackerRow(t, 1000, chat = "unknown")
        assertEquals(0, row.count)
        assertNull(row.title)
    }

    @Test
    fun `sender and text are left out unless asked for`() {
        val t = tracker()
        t.onPosted(event(text = "秘密の本文", sender = "送信者"), 1000)
        val without = TrackerRow(t, 1000, body = false)
        assertNull(without.latestText)
        assertNull(without.latestSender)
        assertEquals(1, without.count)
        val with = TrackerRow(t, 1000, body = true)
        assertEquals("秘密の本文", with.latestText)
        assertEquals("送信者", with.latestSender)
    }

    @Test
    fun `the latest message is the newest one posted`() {
        val t = tracker()
        t.onPosted(event(id = "m2", text = "新しい", at = 2000, inNotification = 2), 2000)
        // A snapshot can arrive out of order and must not replace a newer message.
        t.onPosted(event(id = "m1", text = "古い", at = 1000, snapshot = true, inNotification = 2), 2100)
        assertEquals("新しい", TrackerRow(t, 2200).latestText)
        assertEquals(2, TrackerRow(t, 2200).count)
    }

    @Test
    fun `candidates list the conversations seen, newest first`() {
        val t = tracker()
        t.onPosted(event(chat = "chat-a", id = "a1", title = "A"), 1000)
        t.onPosted(event(chat = "chat-b", id = "b1", title = "B"), 2000)
        val list = t.candidates(2100)
        assertEquals(listOf("chat-b", "chat-a"), list.map { it.chatId })
        assertEquals(listOf("B", "A"), list.map { it.title })
    }

    @Test
    fun `a conversation stays a candidate after it is read`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        t.onRemoved("key-chat-a", 1100)
        val list = t.candidates(1100 + grace)
        assertEquals(1, list.size)
        assertEquals(0, list.single().count)
    }

    @Test
    fun `nextChangeAt is when the grace period of a removed notification ends`() {
        val t = tracker()
        assertNull(t.nextChangeAt())
        t.onPosted(event(), 1000)
        assertNull(t.nextChangeAt())
        t.onRemoved("key-chat-a", 2000)
        assertEquals(2000 + grace, t.nextChangeAt())
    }

    @Test
    fun `nextChangeAt does not apply the reset itself`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        t.onRemoved("key-chat-a", 2000)
        // Asking after the grace period has passed leaves the state for rows() to settle.
        assertEquals(2000 + grace, t.nextChangeAt())
        assertEquals(0, TrackerRow(t, 2000 + grace + 10).count)
        assertNull(t.nextChangeAt())
    }

    @Test
    fun `expire applies a due reset without reading any row`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        t.onRemoved("key-chat-a", 2000)
        t.expire(2000 + grace)
        // Nothing is left to wait for, so a scheduler would stop here.
        assertNull(t.nextChangeAt())
    }

    @Test
    fun `removing an unknown key does nothing`() {
        val t = tracker()
        t.onRemoved("nope", 1000)
        t.onPosted(event(), 1100)
        t.onRemoved("nope", 1200)
        assertEquals(1, TrackerRow(t, 1200).count)
    }

    @Test
    fun `two notifications for one conversation count it as showing until both go`() {
        val t = tracker()
        t.onPosted(event(key = "k1", id = "m1", at = 1000), 1000)
        t.onPosted(event(key = "k2", id = "m2", at = 1100, text = "別の本文"), 1100)
        t.onRemoved("k1", 1200)
        assertNull(t.nextChangeAt())
        assertEquals(2, TrackerRow(t, 1200 + grace).count)
        t.onRemoved("k2", 1300)
        assertEquals(0, TrackerRow(t, 1300 + grace).count)
    }

    @Test
    fun `the oldest idle conversation is dropped when there are too many`() {
        val t = tracker(max = 2)
        t.onPosted(event(chat = "a", id = "a1", key = "ka"), 1000)
        t.onRemoved("ka", 1100)
        t.onPosted(event(chat = "b", id = "b1", key = "kb"), 2000)
        t.onRemoved("kb", 2100)
        t.onPosted(event(chat = "c", id = "c1", key = "kc"), 3000)
        // a and b are both idle; a is the older one.
        assertEquals(setOf("b", "c"), t.candidates(3100).map { it.chatId }.toSet())
    }

    @Test
    fun `a notification that moves to another conversation id leaves the old one`() {
        val t = tracker()
        t.onPosted(event(chat = "old", id = "m1", key = "k"), 1000)
        t.onPosted(event(chat = "new", id = "m2", key = "k"), 1100)
        // The old conversation no longer has a notification, so it resets after the grace period.
        val rows = t.rows(listOf("old", "new"), true, 1100 + grace)
        assertEquals(0, rows[0].count)
        assertEquals(1, rows[1].count)
    }

    @Test
    fun `remembered message ids are capped but counting continues`() {
        val t = ConversationTracker(graceMs = grace, maxConversations = 10, maxSeenIds = 3)
        for (i in 1..6) t.onPosted(event(id = "m$i", inNotification = i), 1000L + i)
        assertEquals(6, TrackerRow(t, 2000).count)
        // An id still remembered is not counted again.
        t.onPosted(event(id = "m6", inNotification = 6), 2100)
        assertEquals(6, TrackerRow(t, 2200).count)
    }

    @Test
    fun `conversations with a showing notification are never dropped`() {
        val t = tracker(max = 1)
        t.onPosted(event(chat = "a", id = "a1", key = "ka"), 1000)
        t.onPosted(event(chat = "b", id = "b1", key = "kb"), 2000)
        assertEquals(2, t.candidates(2100).size)
    }

    @Test
    fun `clear forgets everything`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        t.clear()
        assertEquals(0, TrackerRow(t, 1100).count)
        assertTrue(t.candidates(1100).isEmpty())
    }

    // --- the messages kept for the panel (protocol v2) ---

    @Test
    fun `the newest messages come back oldest first, up to the limit`() {
        val t = tracker()
        for (i in 1..4) {
            t.onPosted(event(id = "m$i", sender = "s$i", text = "t$i", inNotification = i, at = i * 1000L), i * 1000L)
        }
        val all = t.rows(listOf("chat-a"), true, 5000, messageLimit = 20).single()
        assertEquals(listOf("t1", "t2", "t3", "t4"), all.messages.map { it.text })
        assertEquals(listOf("s1", "s2", "s3", "s4"), all.messages.map { it.sender })

        val two = t.rows(listOf("chat-a"), true, 5000, messageLimit = 2).single()
        assertEquals(listOf("t3", "t4"), two.messages.map { it.text })

        // The default is the latest one only.
        assertEquals(listOf("t4"), TrackerRow(t, 5000).messages.map { it.text })
    }

    @Test
    fun `no message is returned unless the body was asked for`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        val row = TrackerRow(t, 1000, body = false)
        assertTrue(row.messages.isEmpty())
        assertNull(row.latestText)
    }

    @Test
    fun `a message seen twice is kept once`() {
        val t = tracker()
        t.onPosted(event(id = "m1", text = "a"), 1000)
        t.onPosted(event(id = "m1", text = "a"), 1100)
        assertEquals(1, t.rows(listOf("chat-a"), true, 1200, messageLimit = 20).single().messages.size)
    }

    @Test
    fun `at most maxMessages are kept and the oldest go first`() {
        val t = ConversationTracker(graceMs = grace, maxMessages = 3)
        for (i in 1..5) {
            t.onPosted(event(id = "m$i", text = "t$i", inNotification = i, at = i * 1000L), i * 1000L)
        }
        val row = t.rows(listOf("chat-a"), true, 6000, messageLimit = 20).single()
        assertEquals(listOf("t3", "t4", "t5"), row.messages.map { it.text })
        // The count is not capped by what is kept.
        assertEquals(5, row.count)
    }

    @Test
    fun `a long text is cut`() {
        val t = ConversationTracker(graceMs = grace, maxTextChars = 5)
        t.onPosted(event(text = "123456789"), 1000)
        assertEquals("12345", t.rows(listOf("chat-a"), true, 1000, messageLimit = 1).single().messages.single().text)
    }

    @Test
    fun `a message with neither sender nor text counts but is not kept`() {
        val t = tracker()
        t.onPosted(event(id = "m1", sender = null, text = null), 1000)
        val row = t.rows(listOf("chat-a"), true, 1000, messageLimit = 20).single()
        assertEquals(1, row.count)
        assertTrue(row.messages.isEmpty())
    }

    @Test
    fun `the messages are dropped with the count once the notification is gone`() {
        val t = tracker()
        t.onPosted(event(id = "m1", text = "a"), 1000)
        t.onPosted(event(id = "m2", text = "b", inNotification = 2), 2000)
        t.onRemoved("key-chat-a", 3000)
        // Within the grace period a replacement may still be coming.
        assertEquals(2, t.rows(listOf("chat-a"), true, 3000 + grace - 1, messageLimit = 20).single().messages.size)
        val after = t.rows(listOf("chat-a"), true, 3000 + grace, messageLimit = 20).single()
        assertEquals(0, after.count)
        assertTrue(after.messages.isEmpty())
    }

    @Test
    fun `clear forgets the messages too`() {
        val t = tracker()
        t.onPosted(event(), 1000)
        t.clear()
        assertTrue(t.rows(listOf("chat-a"), true, 1000, messageLimit = 20).single().messages.isEmpty())
    }

    @Test
    fun `a cut never splits a surrogate pair`() {
        val t = ConversationTracker(graceMs = grace, maxTextChars = 3)
        // "ab" + an emoji (two chars): cutting at 3 would leave half of it.
        t.onPosted(event(text = "ab\uD83D\uDE00cd"), 1000)
        val row = t.rows(listOf("chat-a"), true, 1000, messageLimit = 1).single()
        assertEquals("ab", row.messages.single().text)
        assertEquals("ab", row.latestText)
    }

    // --- a notification that lists several messages ---

    private fun listing(vararg texts: String, id: String? = "m", chat: String = "chat-a", snapshot: Boolean = false, at: Long = 1000) =
        event(
            chat = chat,
            id = id,
            text = texts.last(),
            inNotification = texts.size,
            at = at,
            snapshot = snapshot,
        ).copy(messages = texts.map { EventMessage("送信者", it) })

    private fun texts(t: ConversationTracker, now: Long = 9000) =
        t.rows(listOf("chat-a"), true, now, messageLimit = 20).single().messages.map { it.text }

    @Test
    fun `a notification that lists three messages keeps all three`() {
        val t = tracker()
        t.onPosted(listing("a", "b", "c", id = "m3"), 1000)
        assertEquals(listOf("a", "b", "c"), texts(t))
    }

    @Test
    fun `a notification already showing when the add-on connects keeps what it lists`() {
        val t = tracker()
        t.onPosted(listing("a", "b", "c", id = "m3", snapshot = true), 1000)
        assertEquals(listOf("a", "b", "c"), texts(t))
        // The count is still a lower bound: the three are all it knows of.
        assertTrue(TrackerRow(t, 1000).countIsLowerBound)
    }

    @Test
    fun `a newer notification adds only what follows what is kept`() {
        val t = tracker()
        t.onPosted(listing("a", "b", id = "m2"), 1000)
        t.onPosted(listing("a", "b", "c", id = "m3"), 2000)
        t.onPosted(listing("b", "c", "d", id = "m4"), 3000)
        assertEquals(listOf("a", "b", "c", "d"), texts(t))
    }

    @Test
    fun `a message with a new id that repeats the one before is still kept`() {
        val t = tracker()
        t.onPosted(listing("はい", id = "m1", at = 1000), 1000)
        t.onPosted(listing("はい", id = "m2", at = 2000), 2000)
        assertEquals(listOf("はい", "はい"), texts(t))
    }

    @Test
    fun `a repost without an id does not add the same messages again`() {
        val t = tracker()
        t.onPosted(listing("a", "b", id = null), 1000)
        t.onPosted(listing("a", "b", id = null), 1100)
        assertEquals(listOf("a", "b"), texts(t))
    }

    @Test
    fun `a listed message keeps its own time`() {
        val t = tracker()
        val e = event(id = "m2", text = "b", inNotification = 2, at = 5000)
            .copy(messages = listOf(EventMessage("x", "a", 1111), EventMessage("x", "b", 2222)))
        t.onPosted(e, 5000)
        val row = t.rows(listOf("chat-a"), true, 5000, messageLimit = 20).single()
        assertEquals(listOf(1111L, 2222L), row.messages.map { it.atMs })
    }

    @Test
    fun `the list is still capped when a notification brings many messages`() {
        val t = ConversationTracker(graceMs = grace, maxMessages = 3)
        t.onPosted(listing("1", "2", "3", "4", "5", id = "m5"), 1000)
        assertEquals(listOf("3", "4", "5"), texts(t))
    }
}
