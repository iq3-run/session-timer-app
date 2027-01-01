package com.iq3run.timing_store

import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.Executors
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNull

class DocumentStoreTest {
    private val directory: File = Files.createTempDirectory("timing").toFile()
    private val file = File(directory, "store.json")
    private var now = ClockReading(elapsed = 1_000, wall = 2_000_000, bootCount = 1)
    private var ids = 0
    private var failReplace = false
    private val store = newStore()

    private fun newStore() = DocumentStore(
        file,
        StoreEnvironment(
            clock = { now },
            newStoreId = { "store-${++ids}" },
            replace = { source, target ->
                if (failReplace) throw IOException("disk full")
                Files.move(source.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE)
            },
            earliestWall = 0,
        ),
    )

    @AfterTest
    fun cleanUp() {
        directory.deleteRecursively()
    }

    private fun document() = assertIs<Snapshot.Ready>(store.snapshot()).document

    /** Fails when any of [tasks] throws, which a plain thread would swallow. */
    private fun runConcurrently(tasks: List<() -> Unit>) {
        val pool = Executors.newFixedThreadPool(tasks.size)
        try {
            tasks.map { pool.submit(it) }.forEach { it.get() }
        } finally {
            pool.shutdown()
        }
    }

    private fun append() = store.append("timer", "timer-1", "start", JSONObject())

    private fun commit(doc: JSONObject, vararg processed: Long) = store.commit(
        doc.getString("storeId"),
        doc.getLong("revision"),
        JSONObject().put("done", true),
        processed.toSet(),
    )

    @Test
    fun `append numbers operations and stamps them with T`() {
        assertEquals(1, append())
        now = now.copy(elapsed = 4_000, wall = 2_003_000)
        assertEquals(2, append())

        val inbox = document().getJSONArray("inbox")
        assertEquals(1_000, inbox.getJSONObject(0).getLong("t"))
        assertEquals(4_000, inbox.getJSONObject(1).getLong("t"))
    }

    @Test
    fun `commit drops only the processed operations`() {
        append()
        append()

        assertEquals(true, commit(document(), 1))

        val doc = document()
        assertEquals(true, doc.getJSONObject("state").getBoolean("done"))
        assertEquals(2, doc.getJSONArray("inbox").getJSONObject(0).getLong("seq"))
        assertEquals(1, doc.getJSONArray("inbox").length())
    }

    @Test
    fun `commit is refused when something was appended since the read`() {
        val read = document()
        append()

        assertEquals(false, commit(read))
    }

    @Test
    fun `commit is refused when the clock turned uncertain since the read`() {
        now = now.copy(bootCount = null)
        val read = document()
        now = now.copy(wall = now.wall + 60_000)

        assertEquals(false, commit(read))
        assertEquals(1, document().getJSONObject("clock").getInt("uncertainEpoch"))
    }

    @Test
    fun `commit is refused after the store was recreated`() {
        val read = document()
        store.reset()

        assertEquals(false, commit(read))
        assertNotEquals(read.getString("storeId"), document().getString("storeId"))
    }

    @Test
    fun `refuses more than a hundred pending operations`() {
        repeat(100) { append() }

        assertNull(append())
        assertEquals(100, document().getJSONArray("inbox").length())
    }

    @Test
    fun `a failed write is reported and changes nothing`() {
        append()
        failReplace = true

        assertFailsWith<IOException> { append() }

        failReplace = false
        assertEquals(1, document().getJSONArray("inbox").length())
    }

    @Test
    fun `a corrupt file is reported and left alone until reset`() {
        file.writeText("{ not json")

        assertIs<Snapshot.Corrupt>(store.snapshot())
        assertFailsWith<StoreUnavailableException> { append() }
        assertEquals("{ not json", file.readText())

        store.reset()
        assertEquals(1, append())
    }

    @Test
    fun `a document without its checkpoint is corrupt`() {
        file.writeText(
            """{"schema":1,"storeId":"a","revision":0,"nextSeq":1,"state":{},"inbox":[],""" +
                """"clock":{"base":0,"uncertainEpoch":0,"ckpt":{"t":1}}}""",
        )

        assertIs<Snapshot.Corrupt>(store.snapshot())
    }

    @Test
    fun `a schema that never existed is corrupt`() {
        append()
        file.writeText(file.readText().replace("\"schema\":1", "\"schema\":0"))

        assertIs<Snapshot.Corrupt>(store.snapshot())
    }

    @Test
    fun `reads the document sample shared with the Dart tests`() {
        File("../test_data/document.json").copyTo(file)
        now = ClockReading(elapsed = 70_000, wall = 1_798_761_610_000, bootCount = 3)

        assertEquals(4, append())
        assertEquals(2, document().getJSONArray("inbox").length())
    }

    @Test
    fun `a newer schema is not overwritten`() {
        file.writeText("""{"schema": 2}""")

        assertEquals(Snapshot.NewerSchema(2), store.snapshot())
        assertFailsWith<StoreUnavailableException> { append() }
        assertEquals("""{"schema": 2}""", file.readText())
    }

    @Test
    fun `T continues across a reboot and is re-based once`() {
        append()
        now = ClockReading(elapsed = 500, wall = 2_060_000, bootCount = 2)

        append()
        now = now.copy(elapsed = 1_500, wall = 9_000_000)
        append()

        val inbox = document().getJSONArray("inbox")
        assertEquals(61_000, inbox.getJSONObject(1).getLong("t"))
        assertEquals(62_000, inbox.getJSONObject(2).getLong("t"))
        assertEquals(0, document().getJSONObject("clock").getInt("uncertainEpoch"))
    }

    @Test
    fun `an uncertain reboot is counted`() {
        append()
        now = ClockReading(elapsed = 500, wall = 0, bootCount = 2)

        assertEquals(1, document().getJSONObject("clock").getInt("uncertainEpoch"))

        append()

        val inbox = document().getJSONArray("inbox")
        assertEquals(0, inbox.getJSONObject(0).getInt("epoch"))
        assertEquals(1, inbox.getJSONObject(1).getInt("epoch"))
    }

    @Test
    fun `a re-base that cannot be saved is not handed out`() {
        append()
        now = ClockReading(elapsed = 500, wall = 2_060_000, bootCount = 2)
        failReplace = true
        assertFailsWith<IOException> { store.snapshot() }

        failReplace = false
        val first = assertIs<Snapshot.Ready>(newStore().snapshot()).document.getJSONObject("clock")
        now = now.copy(wall = 9_000_000)
        val second = assertIs<Snapshot.Ready>(newStore().snapshot()).document.getJSONObject("clock")

        assertEquals(first.getLong("base"), second.getLong("base"))
    }

    @Test
    fun `a failed commit keeps the operations`() {
        append()
        val read = document()
        failReplace = true

        assertFailsWith<IOException> { commit(read, 1) }

        failReplace = false
        assertEquals(1, newStore().let { assertIs<Snapshot.Ready>(it.snapshot()) }.document.getJSONArray("inbox").length())
    }

    @Test
    fun `an operation without a number makes the document corrupt`() {
        append()
        file.writeText(file.readText().replace("\"seq\":", "\"x\":"))

        assertIs<Snapshot.Corrupt>(store.snapshot())
    }

    @Test
    fun `commits racing with appends lose nothing`() {
        val processed = mutableSetOf<Long>()
        val writer = { repeat(50) { append() } }
        val reader = {
            repeat(50) {
                val read = document()
                val inbox = read.getJSONArray("inbox")
                val seqs = (0 until inbox.length()).map { inbox.getJSONObject(it).getLong("seq") }
                if (commit(read, *seqs.toLongArray())) processed.addAll(seqs)
            }
        }

        runConcurrently(listOf(writer, reader))

        val pending = document().getJSONArray("inbox")
        val left = (0 until pending.length()).map { pending.getJSONObject(it).getLong("seq") }
        assertEquals((1L..50L).toList(), (processed + left).sorted())
    }

    @Test
    fun `concurrent appends are all kept`() {
        runConcurrently(List(8) { { repeat(10) { append() } } })

        assertEquals(81, document().getLong("nextSeq"))
    }
}
