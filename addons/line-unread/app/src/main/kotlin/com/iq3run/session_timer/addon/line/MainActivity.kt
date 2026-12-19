package com.iq3run.session_timer.addon.line

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import android.provider.Settings
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * The add-on's only screen: whether notification access is on, whether the
 * listener is connected, and a check that the panel service answers. It shows
 * counts only; no group names and no message text are shown or kept.
 */
class MainActivity : Activity() {
    private lateinit var access: TextView
    private lateinit var listener: TextView
    private lateinit var check: TextView
    private val main = Handler(Looper.getMainLooper())
    private val refreshLoop =
        object : Runnable {
            override fun run() {
                refresh()
                main.postDelayed(this, 1000)
            }
        }

    private var connection: ServiceConnection? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = "セッションタイマー LINE 未読"

        val root =
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                val pad = dp(16)
                setPadding(pad, pad, pad, pad)
            }
        label(root, "このアドオンについて", first = true)
        body(
            root,
            "セッションタイマー本体に、LINE の指定したグループの「届いたメッセージの数」を出すための" +
                "アドオンです。通知の内容は保存せず、端末の外へも送りません（このアプリのメモリ上だけ）。",
        )

        label(root, "状態")
        access = body(root)
        listener = body(root)
        root.addView(
            Button(this).apply {
                text = "通知へのアクセス設定を開く"
                setOnClickListener {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                }
            },
        )

        label(root, "つながりの確認")
        body(root, "このアプリの連携用サービスが応答するかを確かめます。会話名や本文は表示しません。")
        check = body(root)
        root.addView(
            Button(this).apply {
                text = "接続の確認"
                setOnClickListener { checkService() }
            },
        )

        label(root, "オンにできないとき")
        body(
            root,
            "Android 13 以降は、ストアを通さずに入れたアプリで、通知へのアクセスをすぐにはオンに" +
                "できないことがあります。端末の「設定」→「アプリ」→「セッションタイマー LINE 未読」→" +
                "右上のメニュー（︙）→「制限された設定を許可」を実行してから、もう一度オンにしてください。" +
                "メニューの名前は端末によって少し違います。",
        )

        setContentView(ScrollView(this).apply { addView(root) })
    }

    override fun onResume() {
        super.onResume()
        main.post(refreshLoop)
    }

    override fun onPause() {
        main.removeCallbacks(refreshLoop)
        super.onPause()
    }

    override fun onDestroy() {
        connection?.let { runCatching { unbindService(it) } }
        connection = null
        super.onDestroy()
    }

    private fun refresh() {
        val granted = isAccessGranted()
        access.text = if (granted) "通知へのアクセス: 許可されています" else "通知へのアクセス: 許可されていません"
        listener.text =
            when {
                !granted -> "通知の読み取り: 停止中（アクセスを許可してください）"
                Runtime.listenerConnected -> "通知の読み取り: 動作中"
                else -> "通知の読み取り: 接続待ち（しばらくしても変わらないときは、アクセスをオフ→オンにしてください）"
            }
    }

    private fun checkService() {
        connection?.let { runCatching { unbindService(it) } }
        check.text = "確認中…"
        val reply =
            Messenger(
                Handler(Looper.getMainLooper()) { msg: Message ->
                    if (msg.what == Protocol.MSG_CANDIDATES) {
                        val data = msg.data
                        val n = data.getParcelableArray(Protocol.KEY_CANDIDATES)?.size ?: 0
                        check.text =
                            "応答あり: プロトコル v${data.getInt(Protocol.KEY_PROTOCOL)}、" +
                            "見つかった会話は $n 件（状態: ${data.getString(Protocol.KEY_STATUS)}）"
                    }
                    true
                },
            )
        val conn =
            object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName, service: IBinder) {
                    try {
                        Messenger(service).send(
                            Message.obtain(null, Protocol.MSG_LIST_CANDIDATES).apply { replyTo = reply },
                        )
                    } catch (e: RemoteException) {
                        check.text = "応答なし: ${e.javaClass.simpleName}"
                    }
                }

                override fun onServiceDisconnected(name: ComponentName) = Unit
            }
        connection = conn
        val intent = Intent().setComponent(ComponentName(this, PanelService::class.java))
        if (!bindService(intent, conn, Context.BIND_AUTO_CREATE)) {
            check.text = "連携用サービスに接続できませんでした"
        }
    }

    private fun isAccessGranted(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return enabled?.contains(packageName) == true
    }

    private fun label(parent: LinearLayout, value: String, first: Boolean = false) {
        parent.addView(
            TextView(this).apply {
                text = value
                setTypeface(typeface, Typeface.BOLD)
                setPadding(0, if (first) 0 else dp(20), 0, dp(4))
            },
        )
    }

    private fun body(parent: LinearLayout, value: String = ""): TextView =
        TextView(this)
            .apply {
                text = value
                setPadding(0, 0, 0, dp(8))
            }.also { parent.addView(it) }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
