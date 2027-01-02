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
            replace = ::move,
            earliestWall = 0,
        ),
    )

    private val referenceFile = File(directory, "reference.json")
    private var bootCount: Int? = 7

    private fun move(source: File, target: File) {
        Files.move(source.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE)
    }

    @AfterTest
    fun cleanUp() {
        directory.deleteRecursively()
    }

    private fun run(method: String, vararg arguments: Pair<String, Any>) =
        StoreCalls(store, ClockReferenceFile(referenceFile, ::move), { bootCount }, mapOf(*arguments)::get).run(method)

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
    fun `keeps the clock reference across instances, replacing it as a whole`() {
        assertNull(run("readClockReference"))
        assertNull(run("writeClockReference", "text" to "a longer first text"))
        assertNull(run("writeClockReference", "text" to "second"))

        assertEquals("second", run("readClockReference"))
        assertEquals(listOf("reference.json"), directory.list()?.toList())
    }

    @Test
    fun `tells the boot count, or null where there is none`() {
        assertEquals(7, run("bootCount"))
        bootCount = null
        assertNull(run("bootCount"))
    }

    @Test
    fun `reports an unknown method`() {
        assertSame(UnknownMethod, run("nope"))
    }
}
