package com.iq3run.session_timer

import android.content.Context
import android.util.Log
import com.iq3run.timing_store.Snapshot
import com.iq3run.timing_store.TimingStore
import org.json.JSONException
import java.io.IOException

private const val TAG = "TimingWidgetStore"

object TimingWidgetStore {
    /** Null when the store cannot be used; the app is where that gets resolved. */
    fun read(context: Context): TimingWidgetState? = try {
        val snapshot = TimingStore.of(context).snapshot()
        (snapshot as? Snapshot.Ready)?.let { TimingWidgetState.of(it.document) }
    } catch (e: IOException) {
        Log.e(TAG, "cannot read the timing store", e)
        null
    } catch (e: JSONException) {
        Log.e(TAG, "unreadable timing document", e)
        null
    }
}
