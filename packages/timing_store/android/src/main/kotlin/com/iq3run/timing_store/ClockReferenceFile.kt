package com.iq3run.timing_store

import java.io.File

/**
 * What the last time sync found, as text only Dart understands. Apart from the
 * timing document: losing this costs no more than another sync.
 */
class ClockReferenceFile(private val file: File, private val replace: (source: File, target: File) -> Unit) {
    @Synchronized
    fun read(): String? = if (file.exists()) file.readText() else null

    @Synchronized
    fun write(text: String) = writeAtomically(file, text, replace)
}
