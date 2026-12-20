package com.iq3run.session_timer.addon.line

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class IntentBookTest {
    @Test
    fun `returns the action put for a chat`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "openA")
        assertEquals("openA", book.forChat("chatA"))
    }

    @Test
    fun `returns null for a chat nothing was put for`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "openA")
        assertNull(book.forChat("chatB"))
    }

    @Test
    fun `a repost under the same key replaces the action`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "old")
        book.put("k1", "chatA", "new")
        assertEquals("new", book.forChat("chatA"))
        assertEquals(1, book.size())
    }

    @Test
    fun `the newest notification of a chat wins`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "first")
        book.put("k2", "chatA", "second")
        assertEquals("second", book.forChat("chatA"))
        // Reposting the older one makes it the newest.
        book.put("k1", "chatA", "first-again")
        assertEquals("first-again", book.forChat("chatA"))
    }

    @Test
    fun `removing a notification drops its action`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "openA")
        book.remove("k1")
        assertNull(book.forChat("chatA"))
    }

    @Test
    fun `removing one notification keeps an older one of the same chat`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "first")
        book.put("k2", "chatA", "second")
        book.remove("k2")
        assertEquals("first", book.forChat("chatA"))
    }

    @Test
    fun `clear forgets everything`() {
        val book = IntentBook<String>()
        book.put("k1", "chatA", "openA")
        book.put("k2", "chatB", "openB")
        book.clear()
        assertNull(book.forChat("chatA"))
        assertNull(book.forChat("chatB"))
        assertEquals(0, book.size())
    }

    @Test
    fun `the oldest entries go first once the cap is reached`() {
        val book = IntentBook<String>(maxEntries = 2)
        book.put("k1", "chatA", "a")
        book.put("k2", "chatB", "b")
        book.put("k3", "chatC", "c")
        assertNull(book.forChat("chatA"))
        assertEquals("b", book.forChat("chatB"))
        assertEquals("c", book.forChat("chatC"))
        assertEquals(2, book.size())
    }
}
