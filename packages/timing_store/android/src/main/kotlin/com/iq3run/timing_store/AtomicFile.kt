package com.iq3run.timing_store

import java.io.File
import java.io.FileOutputStream

/** Replaces [file] as a whole or not at all. [replace] must be atomic, or throw. */
internal fun writeAtomically(file: File, text: String, replace: (source: File, target: File) -> Unit) {
    val temp = File(file.path + ".tmp")
    FileOutputStream(temp).use {
        it.write(text.toByteArray())
        it.fd.sync()
    }
    replace(temp, file)
}
