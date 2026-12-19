package com.iq3run.session_timer.addon.line

/**
 * What a LINE notification's message list says: how many messages it holds
 * and who sent / what said the newest one. Pure, so it can be tested.
 */
data class MessageSummary(val count: Int, val lastSender: String?, val lastText: String?) {
    companion object {
        /**
         * Every entry is one message, even one with no text (a sticker or an
         * image carries none), so [count] is the number of entries. Only the
         * sender and text of the newest one are kept, both possibly null.
         */
        fun of(messages: List<Pair<String?, String?>>): MessageSummary {
            val last = messages.lastOrNull()
            return MessageSummary(messages.size, last?.first, last?.second)
        }
    }
}
