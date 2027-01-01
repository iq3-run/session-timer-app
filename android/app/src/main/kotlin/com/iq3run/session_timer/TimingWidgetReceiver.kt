package com.iq3run.session_timer

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import com.iq3run.timing_store.TimingStore
import es.antonborri.home_widget.HomeWidgetBackgroundWorker
import io.flutter.FlutterInjector
import org.json.JSONException
import org.json.JSONObject
import java.io.IOException

private const val TAG = "TimingWidgetReceiver"

/**
 * Records a button tap in the timing store first, so that it carries the time of the tap, then
 * wakes Dart to apply it. Not exported: only this app's own widgets send to it.
 */
class TimingWidgetReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val uri = intent.data ?: return
        val button = WidgetButton.of(uri.host, uri.pathSegments.firstOrNull()) ?: return
        if (record(context, button.operation)) wakeDart(context, uri)
    }

    // A full store records nothing, but Dart still has to be woken to empty it.
    private fun record(context: Context, operation: WidgetOperation): Boolean = try {
        val args = JSONObject().putOpt("ms", operation.ms)
        val store = TimingStore.of(context)
        val seq = store.append(operation.kind, operation.target, operation.action, args)
        if (seq == null) Log.w(TAG, "the timing store is full")
        true
    } catch (e: IOException) {
        Log.e(TAG, "cannot record ${operation.kind}/${operation.action}", e)
        false
    } catch (e: JSONException) {
        Log.e(TAG, "cannot record ${operation.kind}/${operation.action}", e)
        false
    }

    private fun wakeDart(context: Context, uri: Uri) {
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context.applicationContext)
            loader.ensureInitializationComplete(context.applicationContext, null)
            HomeWidgetBackgroundWorker.enqueueWork(context, Intent().setData(uri))
        } catch (e: RuntimeException) {
            Log.e(TAG, "cannot wake Dart for $uri; the operation stays recorded", e)
        }
    }

    companion object {
        // The URI is part of a PendingIntent's identity, so each button keeps its own.
        fun pendingIntent(context: Context, button: WidgetButton): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                0,
                Intent(context, TimingWidgetReceiver::class.java)
                    .setData(Uri.parse("homewidget://${button.host}/${button.path}"))
                    // The background broadcast queue would delay the recorded time.
                    .addFlags(Intent.FLAG_RECEIVER_FOREGROUND),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
    }
}
