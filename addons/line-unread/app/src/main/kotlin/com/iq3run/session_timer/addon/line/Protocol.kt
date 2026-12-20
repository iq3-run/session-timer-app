package com.iq3run.session_timer.addon.line

/**
 * The messages the session-timer app and this add-on exchange (protocol v4).
 *
 * The app binds to [PanelService] and talks through a `Messenger`: it sends
 * the `MSG_*` requests below with `replyTo` set, and gets `MSG_STATE` /
 * `MSG_CANDIDATES` back. Each payload is a `Bundle`. See
 * `plans/feat-external-panel.md` for the full description.
 */
object Protocol {
    const val VERSION = 4

    /** Defined by the main app (`signature`); the add-on's service requires it. */
    const val PERMISSION = "com.iq3run.session_timer.permission.PANEL_DATA"

    /** The most conversations one registration may watch. */
    const val MAX_TARGETS = 3

    /** The most messages kept (and returned) per conversation. */
    const val MAX_MESSAGES = 20

    /** Longer message texts are cut to this many characters. */
    const val MAX_TEXT_CHARS = 2000

    // App -> add-on.
    const val MSG_REGISTER = 1
    const val MSG_UNREGISTER = 2
    const val MSG_LIST_CANDIDATES = 3

    /** Asks for the action that opens one watched conversation in LINE. */
    const val MSG_OPEN_CHAT = 4

    /** Takes one watched conversation as read: its count and messages start again from none. */
    const val MSG_MARK_READ = 5

    // Add-on -> app.
    const val MSG_STATE = 101
    const val MSG_CANDIDATES = 102

    /** The answer to [MSG_OPEN_CHAT]: [KEY_CHAT_ID] and, when LINE has one showing, [KEY_OPEN_INTENT]. */
    const val MSG_OPEN_TARGET = 103

    // Bundle keys.
    const val KEY_PROTOCOL = "protocol"
    const val KEY_CHAT_IDS = "chatIds"
    const val KEY_INCLUDE_BODY = "includeBody"

    /** How many of the newest messages each row carries (1..[MAX_MESSAGES]; default 1). */
    const val KEY_MESSAGE_LIMIT = "messageLimit"
    const val KEY_STATUS = "status"
    const val KEY_ROWS = "rows"
    const val KEY_CANDIDATES = "candidates"
    const val KEY_CHAT_ID = "chatId"

    /** A `PendingIntent` taken from the conversation's notification. Absent when none is showing. */
    const val KEY_OPEN_INTENT = "openIntent"

    // Row keys.
    const val ROW_CHAT_ID = "chatId"
    const val ROW_TITLE = "title"
    const val ROW_COUNT = "count"
    const val ROW_COUNT_IS_LOWER_BOUND = "countIsLowerBound"
    const val ROW_LATEST_SENDER = "latestSender"
    const val ROW_LATEST_TEXT = "latestText"
    const val ROW_LATEST_AT_MS = "latestAtMs"

    /** The newest messages, oldest first (only when the body was asked for). */
    const val ROW_MESSAGES = "messages"

    // Message keys (inside [ROW_MESSAGES]).
    const val MESSAGE_SENDER = "sender"
    const val MESSAGE_TEXT = "text"
    const val MESSAGE_AT_MS = "atMs"

    // Status values.
    const val STATUS_READY = "ready"
    const val STATUS_ACCESS_NOT_GRANTED = "accessNotGranted"
    const val STATUS_NO_TARGETS = "noTargets"
}
