package com.iq3run.session_timer

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import android.widget.RemoteViews
import com.iq3run.timing_store.TimingStore
import es.antonborri.home_widget.HomeWidgetBackgroundWorker
import io.flutter.FlutterInjector
import org.json.JSONObject

private const val TAG = "SpikeF0"
private const val TAP = "com.iq3run.session_timer.SPIKE_TAP"

/** F0 V4: record first, then wake Dart through home_widget's public worker. */
class SpikeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val count = intent.getIntExtra("count", 1)
        repeat(count) { TimingStore.append(context, "receiver") }
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context.applicationContext)
        loader.ensureInitializationComplete(context.applicationContext, null)
        HomeWidgetBackgroundWorker.enqueueWork(context, Intent().setData(Uri.parse("spike://process")))
        Log.i(TAG, "recorded $count and woke Dart")
        SpikeWidgetProvider.redraw(context)
    }
}

/** F0 V1/V5: a provider reading the same file without any Flutter engine. */
class SpikeWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        draw(context, manager, ids)
    }

    companion object {
        fun redraw(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, SpikeWidgetProvider::class.java))
            draw(context, manager, ids)
        }

        private fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val doc = JSONObject(TimingStore.read(context))
            val text = "boot ${TimingStore.clock(context)["bootCount"]}\n" +
                "pending ${doc.getJSONArray("inbox").length()} / applied ${doc.getJSONArray("applied").length()}\n" +
                "tap to record"
            Log.i(TAG, "provider drew ${ids.size}: ${text.replace('\n', ' ')}")
            val tap = PendingIntent.getBroadcast(
                context,
                0,
                Intent(context, SpikeReceiver::class.java).setAction(TAP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val views = RemoteViews(context.packageName, R.layout.spike_widget)
            views.setTextViewText(R.id.spike_text, text)
            views.setOnClickPendingIntent(R.id.spike_text, tap)
            ids.forEach { manager.updateAppWidget(it, views) }
        }
    }
}
