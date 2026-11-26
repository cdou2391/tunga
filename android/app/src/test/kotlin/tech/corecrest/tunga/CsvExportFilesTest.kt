package tech.corecrest.tunga

import java.io.File
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CsvExportFilesTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test fun rejectsPathsAndOtherFileTypes() {
        assertTrue(CsvExportFiles.validName("tunga-transactions-20261110.csv"))
        listOf("../ledger.csv", "/private.csv", "a/b.csv", "a\\b.csv", "x.db", "", ".csv")
            .forEach { assertFalse(CsvExportFiles.validName(it)) }
    }

    @Test fun concurrentExportsNeverOverwriteEachOther() {
        val directory = temporary.newFolder()
        val first = CsvExportFiles.prepare(directory, byteArrayOf(1, 2, 3))
        val second = CsvExportFiles.prepare(directory, byteArrayOf(4, 5))
        assertNotEquals(first, second)
        assertArrayEquals(byteArrayOf(1, 2, 3), first.readBytes())
        assertArrayEquals(byteArrayOf(4, 5), second.readBytes())
        assertEquals(directory.canonicalFile, first.parentFile.canonicalFile)
    }

    @Test fun cleanupRemovesOnlyOldCsvFilesInTheExportCache() {
        val directory = temporary.newFolder()
        val stale = File(directory, "old.csv").apply { writeText("old"); setLastModified(1) }
        val other = File(directory, "keep.txt").apply { writeText("keep"); setLastModified(1) }
        val nested = File(directory, "folder.csv").apply { mkdir() }
        val recent = CsvExportFiles.prepare(directory, byteArrayOf(1))
        assertFalse(stale.exists())
        assertTrue(other.exists())
        assertTrue(nested.isDirectory)
        assertTrue(recent.exists())
    }
}
