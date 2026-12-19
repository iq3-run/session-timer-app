package com.iq3run.session_timer.addon.probe

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.os.Bundle
import android.provider.Settings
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
            addTextChangedListener(
                object : TextWatcher {
                    override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}

                    override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}

                    override fun afterTextChanged(s: Editable?) = refresh()
                },
            )
        }
        root.addView(groupName)

        root.addView(
            CheckBox(this).apply {
                text = "LINE 以外のアプリも記録する（動作確認用）"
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
        NotificationLog.onChanged = ::refresh
        refresh()
    }

    override fun onPause() {
        NotificationLog.onChanged = null
        super.onPause()
    }

    private fun refresh() {
        val granted = isAccessGranted()
        status.text =
            if (granted) {
                "通知へのアクセス: 許可済み"
            } else {
                "通知へのアクセス: 未許可\n" +
                    "（端末の設定で、このアプリに通知へのアクセスを許可してください。" +
                    "許可できないときは README の「制限された設定」を見てください）"
            }

        val wanted = groupName.text.toString().trim()
        unread.text = describeUnread(wanted)

        val entries = NotificationLog.snapshot()
        log.text =
            if (entries.isEmpty()) {
                "（まだ何も記録されていません）"
            } else {
                entries.joinToString("\n\n") { format(it, wanted) }
            }
    }

    /** "Unread" as far as notifications can tell: is anything about the group still showing? */
    private fun describeUnread(wanted: String): String {
        val service = ProbeListenerService.instance
            ?: return "（通知へのアクセスが許可されて、接続されると表示されます）"
        val active =
            service.activeNotifications.orEmpty()
                .filter { NotificationLog.accepts(it.packageName) }
                .map { ProbeListenerService.toEntry("active", it, null) }
                .filter { !it.isGroupSummary && matches(it, wanted) }
        if (active.isEmpty()) {
            return "なし（このグループの通知は、いま出ていません）"
        }
        val latest = active.maxByOrNull { it.atMs }!!
        val body = latest.messages.lastOrNull() ?: latest.text ?: latest.bigText ?: "（本文が取れません）"
        return "あり（通知 ${active.size} 件）\n最新: $body"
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
            append("まとめ通知: ").append(e.isGroupSummary)
            append(" / category: ").append(e.category ?: "なし")
            append(" / channel: ").append(e.channelId ?: "なし").append('\n')
            append("extras: ").append(e.extraKeys)
        }
    }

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

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
