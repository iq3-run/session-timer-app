package com.iq3run.session_timer.addon.line

import android.app.PendingIntent
import android.os.Handler
import android.os.Looper

/**
 * State shared by the listener service and the panel service. Both run in
 * this app's one process; nothing here is written to disk.
 */
object Runtime {
    val tracker = ConversationTracker()

    /** What opens each conversation, taken from its notification. Memory only. */
    val intents = IntentBook<PendingIntent>()

    @Volatile
    var listenerConnected = false

    @Volatile
    private var panel: PanelService? = null

    private val main = Handler(Looper.getMainLooper())

    fun attach(service: PanelService) {
        panel = service
    }

    fun detach(service: PanelService) {
        if (panel === service) panel = null
    }

    /** Tells the connected apps that the counts may have changed. */
    fun changed() {
        main.post { panel?.pushToClients() }
    }
}
