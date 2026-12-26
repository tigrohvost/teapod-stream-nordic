package com.teapodstream.teapodstream

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.File
import java.io.IOException
import java.nio.file.Files

class NativeLogStoreTest {
    private val root = Files.createTempDirectory("log-store").toFile()
    private val current = File(root, "current")
    private val previous = File(root, "previous")
    private val store = NativeLogStore(current, previous)

    @After fun cleanUp() { root.deleteRecursively() }

    @Test fun readsLastTwoThousandNonBlankLinesAcrossRotationAndClearsBothFiles() {
        assertEquals(emptyList<String>(), store.read())
        previous.writeText((1..2000).joinToString("\n"))
        current.writeText("\n2001\n  \n2002\n")
        assertEquals((3..2002).map { it.toString() }, store.read())
        store.clear()
        assertFalse(previous.exists())
        assertEquals("", current.readText())
        store.clear()
        assertEquals(emptyList<String>(), store.read())
    }

    @Test fun aReadErrorIsDifferentFromAnEmptyJournal() {
        current.mkdir()
        assertThrows(IOException::class.java) { store.read() }
        assertThrows(IOException::class.java) { store.clear() }
    }

    @Test fun failingToRemoveThePreviousJournalDoesNotTruncateTheCurrentOne() {
        previous.mkdir()
        File(previous, "inside").writeText("test")
        current.writeText("line")
        assertThrows(IOException::class.java) { store.clear() }
        assertEquals("line", current.readText())
    }
}
