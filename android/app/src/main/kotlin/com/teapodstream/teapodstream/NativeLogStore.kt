package com.teapodstream.teapodstream

import java.io.File
import java.io.IOException
import java.util.ArrayDeque

/** Call under the same lock used by the service when it appends or rotates. */
internal class NativeLogStore(private val current: File, private val previous: File) {
    fun read(): List<String> {
        val lines = ArrayDeque<String>()
        for (file in listOf(previous, current)) {
            if (!file.exists()) continue
            file.forEachLine { line ->
                if (line.isNotBlank()) {
                    if (lines.size == 2000) lines.removeFirst()
                    lines.addLast(line)
                }
            }
        }
        return lines.toList()
    }

    fun clear() {
        if (current.exists() && !current.isFile) throw IOException()
        if (previous.exists() && (!previous.isFile || !previous.delete())) throw IOException()
        current.writeText("")
    }
}
