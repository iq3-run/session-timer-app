package com.iq3run.timing_store

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame

class StoreCallsTest {
    private val directory: File = Files.createTempDirectory("timing").toFile()
    private val store = DocumentStore(
        File(directory, "store.json"),
        StoreEnvironment(
            clock = { ClockReading(elapsed = 1, wall = 1, bootCount = 1) },
            newStoreId = { "id" },
            replace = { source, target ->
                Files.move(source.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE)
            },
            earliestWall = 0,
        ),
    )

    @AfterTest
    fun cleanUp() {
        directory.deleteRecursively()
    }

    private fun run(method: String, vararg arguments: Pair<String, Any>) =
        StoreCalls(store, mapOf(*arguments)::get).run(method)

    @Test
    fun `calls without a result answer null, which the codec can encode`() {
        assertNull(run("checkpoint"))
        assertNull(run("reset"))
    }

    @Test
    fun `accepts the number types the codec decodes`() {
        val arguments = arrayOf("kind" to "timer", "target" to "1", "action" to "start", "args" to "{}")
        assertEquals(1L, run("append", *arguments))

        val committed = run("commit", "storeId" to "id", "revision" to 1, "state" to "{}", "processed" to listOf(1))

        assertEquals(true, committed)
    }

    @Test
    fun `reports an unknown method`() {
        assertSame(UnknownMethod, run("nope"))
    }
}
