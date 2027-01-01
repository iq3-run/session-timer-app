package com.iq3run.session_timer

import org.json.JSONArray
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class WidgetButtonTest {
    // The Dart side applies the same sample.
    @Test
    fun `every button records what the shared sample says`() {
        val sample = JSONArray(File("../../packages/timing_store/test_data/widget_operations.json").readText())
        assertEquals(WidgetButton.entries.size, sample.length())
        for (i in 0 until sample.length()) {
            val expected = sample.getJSONObject(i)
            val (host, path) = expected.getString("button").split("/")
            val operation = WidgetButton.of(host, path)!!.operation
            val args = expected.getJSONObject("args")
            assertEquals(expected.getString("kind"), operation.kind)
            assertEquals(expected.getString("target"), operation.target)
            assertEquals(expected.getString("action"), operation.action)
            assertEquals(if (args.has("ms")) args.getLong("ms") else null, operation.ms)
        }
    }

    @Test
    fun `an unknown URI is no button`() {
        assertNull(WidgetButton.of("stopwatch", "toggle"))
        assertNull(WidgetButton.of(null, null))
    }
}
