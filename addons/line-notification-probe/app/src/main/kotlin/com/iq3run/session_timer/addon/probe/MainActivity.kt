package com.iq3run.session_timer.addon.probe

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.text.Editable
import android.text.TextWatcher
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * One screen: whether notification access is granted, which group to watch,
 * a guess at "unread" from what is showing now, and the raw log of what the
 * system told us. Everything shown here is in memory only.
 */
class MainActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var unread: TextView
    private lateinit var log: TextView
    private lateinit var groupName: EditText
    private val time = SimpleDateFormat("HH:mm:ss", Locale.JAPAN)
    private val main = Handler(Looper.getMainLooper())
    private val refreshNow = Runnable { refresh() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = "LINE通知の試作"

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val pad = dp(16)
            setPadding(pad, pad, pad, pad)
        }
        status = text(root, bold = true)

        root.addView(
            Button(this).apply {
                text = "通知へのアクセス設定を開く"
                setOnClickListener {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                }
            },
        )

        label(root, "監視するグループ名（含む。空ならすべての会話）")
        groupName = EditText(this).apply {
            setSingleLine()
            hint = "例: 〇〇サークル"
            setText(NotificationLog.groupFilter)
            addTextChangedListener(
                object : TextWatcher {
                    override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}

                    override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}

                    override fun afterTextChanged(s: Editable?) {
                        NotificationLog.groupFilter = s?.toString().orEmpty()
                        refresh()
                    }
                },
            )
        }
        root.addView(groupName)

        root.addView(
            CheckBox(this).apply {
                text = "LINE 以外のアプリも記録する（動作確認用。他のアプリの通知の内容が画面に出ます）"
                isChecked = NotificationLog.packageFilter == null
                setOnCheckedChangeListener { _, checked ->
                    NotificationLog.packageFilter = if (checked) null else NotificationLog.LINE_PACKAGE
                    refresh()
                }
            },
        )

        label(root, "未読の推定（いま出ている通知から）")
        unread = text(root)

        root.addView(
            Button(this).apply {
                text = "記録を消す"
                setOnClickListener { NotificationLog.clear() }
            },
        )

        label(root, "記録（新しい順。ディスクには書かず、メモリ上だけ。プロセスが終わる（強制停止・再起動）と消えます）")
        log = text(root, mono = true)

        setContentView(
            ScrollView(this).apply {
                fitsSystemWindows = true
                addView(root)
            },
        )
    }

    override fun onResume() {
        super.onResume()
        NotificationLog.onChanged = ::scheduleRefresh
        // After an update or a process kill the grant can stay while the system
        // has not bound the service again; ask it to.
        if (isAccessGranted() && ProbeListenerService.instance == null) {
            NotificationListenerService.requestRebind(
                ComponentName(this, ProbeListenerService::class.java),
            )
        }
        refresh()
    }

    override fun onPause() {
        NotificationLog.onChanged = null
        main.removeCallbacks(refreshNow)
        super.onPause()
    }

    /** A burst of notifications rebuilds the screen once, not once per notification. */
    private fun scheduleRefresh() {
        main.removeCallbacks(refreshNow)
        main.postDelayed(refreshNow, 200)
    }

    private fun refresh() {
        val granted = isAccessGranted()
        status.text =
            if (granted) {
                if (ProbeListenerService.instance != null) {
                    "通知へのアクセス: 許可済み（接続中）"
                } else {
                    "通知へのアクセス: 許可済み（まだ接続されていません。少し待つか、アプリを開き直してください）"
                }
            } else {
                "通知へのアクセス: 未許可\n" +
                    "（端末の設定で、このアプリに通知へのアクセスを許可してください。" +
                    "許可できないときは README の「制限された設定」を見てください）"
            }

        val wanted = groupName.text.toString().trim()
        unread.text = describeUnread(wanted)

        val entries = NotificationLog.snapshot().take(MAX_SHOWN)
        val shown =
            if (entries.isEmpty()) {
                "（まだ何も記録されていません）"
            } else {
                entries.joinToString("\n\n") { format(it, wanted) }
            }
        // Setting the same text again would drop a selection the user is making.
        if (log.text.toString() != shown) log.text = shown
    }

    /**
     * "Unread" as far as notifications can tell. LINE keeps one notification
     * per conversation and grows it, so the number of notifications is not the
     * number of unread messages: show what the notification itself says (the
     * unread count it carries, and how many messages it holds) next to it.
     */
    private fun describeUnread(wanted: String): String {
        val service = ProbeListenerService.instance
            ?: return "（通知へのアクセスが許可されて、接続されると表示されます）"
        val active =
            service.safeActiveNotifications()
                // Always LINE only: the "record other apps" switch widens what is
                // logged, not what counts as an unread LINE message.
                .filter { it.packageName == NotificationLog.LINE_PACKAGE }
                .map { ProbeListenerService.toEntry("active", it, null) }
                .filter { !it.isGroupSummary && matches(it, wanted) }
        if (active.isEmpty()) {
            return "なし（${target(wanted)}の通知は、いま出ていません）"
        }
        // One conversation can show more than one notification; group them by LINE's chat id.
        val conversations = active.groupBy { UnreadCounter.chatOf(it) }
        // LINE keeps the notification's own unread count at 0, so it is only shown, not used.
        fun unreadOf(chat: String, group: List<LogEntry>): Int =
            maxOf(UnreadCounter.count(chat), group.maxOf { it.messages.size }, 1)
        val estimate = conversations.entries.sumOf { (chat, group) -> unreadOf(chat, group) }
        return buildString {
            append("推定 ").append(estimate).append(" 件（会話 ").append(conversations.size)
                .append(" 件、通知 ").append(active.size).append(" 件）\n")
            for ((chat, group) in conversations) {
                val latest = group.maxByOrNull { it.atMs }!!
                val body = latest.messages.lastOrNull() ?: latest.text ?: latest.bigText ?: "（本文が取れません）"
                append("・会話 …").append(chat.takeLast(6)).append(": ")
                append("届いた数=").append(UnreadCounter.count(chat))
                append(" / messages=").append(latest.messages.size).append(" 件")
                append(" / 通知の未読数=").append(latest.unreadExtra ?: "なし").append('\n')
                append("  最新: ").append(body).append('\n')
            }
        }.trimEnd()
    }

    private fun matches(entry: LogEntry, wanted: String): Boolean {
        if (wanted.isEmpty()) return true
        return listOfNotNull(entry.conversationTitle, entry.title, entry.subText)
            .any { it.contains(wanted, ignoreCase = true) }
    }

    private fun format(e: LogEntry, wanted: String): String {
        val mark = if (matches(e, wanted) && wanted.isNotEmpty()) " ★監視中のグループ" else ""
        if (e.kind == "connected") return "${time.format(Date(e.atMs))} 接続しました"
        return buildString {
            append(time.format(Date(e.atMs))).append(' ').append(e.kind)
            append(" #").append(e.key.takeLast(8))
            e.reason?.let { append(" / 理由: ").append(it) }
            append(mark).append('\n')
            append("pkg: ").append(e.pkg).append('\n')
            append("グループ名(conversationTitle): ").append(e.conversationTitle ?: "なし").append('\n')
            append("グループ会話か: ").append(e.isGroupConversation ?: "不明").append('\n')
            append("title: ").append(e.title ?: "なし").append('\n')
            append("text: ").append(e.text ?: "なし").append('\n')
            if (e.bigText != null && e.bigText != e.text) append("bigText: ").append(e.bigText).append('\n')
            if (e.subText != null) append("subText: ").append(e.subText).append('\n')
            if (e.messages.isNotEmpty()) {
                append("messages(").append(e.messages.size).append("件): ")
                    .append(e.messages.joinToString(" | ")).append('\n')
            }
            append("未読数(conversationUnreadMessageCount): ").append(e.unreadExtra ?: "なし").append('\n')
            append("line.chat.id: ").append(e.chatId?.let { "…" + it.takeLast(6) } ?: "なし")
            append(" / line.message.id: ").append(e.lineMessageId?.let { "…" + it.takeLast(6) } ?: "なし").append('\n')
            append("まとめ通知: ").append(e.isGroupSummary)
            append(" / category: ").append(e.category ?: "なし")
            append(" / channel: ").append(e.channelId ?: "なし").append('\n')
            append("extras: ").append(e.extraKeys)
        }
    }

    private fun target(wanted: String): String = if (wanted.isEmpty()) "どの会話" else "このグループ"

    private fun isAccessGranted(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return enabled?.contains(packageName) == true
    }

    private fun label(parent: LinearLayout, value: String) {
        parent.addView(
            TextView(this).apply {
                text = value
                setTypeface(typeface, Typeface.BOLD)
                setPadding(0, dp(16), 0, dp(4))
            },
        )
    }

    private fun text(parent: LinearLayout, bold: Boolean = false, mono: Boolean = false): TextView =
        TextView(this)
            .apply {
                if (bold) setTypeface(typeface, Typeface.BOLD)
                if (mono) {
                    typeface = Typeface.MONOSPACE
                    textSize = 11f
                }
                setTextIsSelectable(true)
                setPadding(0, dp(4), 0, dp(4))
            }.also { parent.addView(it, LinearLayout.LayoutParams(-1, -2)) }

    private companion object {
        /** Showing every kept entry makes each refresh slow; the newest are what matter. */
        const val MAX_SHOWN = 100
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
