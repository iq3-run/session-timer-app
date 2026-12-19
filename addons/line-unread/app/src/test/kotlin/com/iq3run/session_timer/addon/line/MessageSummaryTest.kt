package com.iq3run.session_timer.addon.line

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MessageSummaryTest {
    @Test
    fun `no messages`() {
        val s = MessageSummary.of(emptyList())
        assertEquals(0, s.count)
        assertNull(s.lastText)
        assertNull(s.lastSender)
    }

    @Test
    fun `messages without text still count`() {
        // A sticker and an image carry no text, but each is a message.
        val s = MessageSummary.of(listOf("A" to "こんにちは", "B" to null, "A" to null))
        assertEquals(3, s.count)
    }

    @Test
    fun `the newest message supplies the sender and text, even when its text is missing`() {
        val s = MessageSummary.of(listOf("A" to "古い", "B" to null))
        assertEquals("B", s.lastSender)
        assertNull(s.lastText)
    }

    @Test
    fun `the notification floor counts text-less messages`() {
        // Feeding the summary's count to the tracker keeps the floor at the real size.
        val t = ConversationTracker()
        val summary = MessageSummary.of(listOf("A" to "x", "B" to null, "B" to null))
        t.onPosted(
            NotificationEvent("k", "c", "G", summary.lastSender, summary.lastText, "m3", summary.count, 1000, false),
            1000,
        )
        assertEquals(3, t.rows(listOf("c"), false, 1000).single().count)
    }
}
