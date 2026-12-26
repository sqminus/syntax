package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.vault.VaultZipEntry
import com.yuanjiasu.syntax.vault.VaultZipExporter
import java.io.IOException
import java.io.File
import java.nio.file.Files
import java.time.LocalDate
import java.util.zip.ZipFile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class VaultZipExporterTest {
    @Test
    fun exportZipsEveryVaultFileWithRelativePaths() {
        val root = Files.createTempDirectory("vault").toFile()
        val cache = Files.createTempDirectory("cache").toFile()
        try {
            File(root, "workouts").mkdirs()
            File(root, "workouts/2026-12-01_0900.workout.md").writeText("# Push\n")
            File(root, "next.md").writeText("# Next\n")
            File(root, ".syntax").mkdirs()
            File(root, ".syntax/config.yaml").writeText("rest: 90\n")

            val zip = VaultZipExporter.export(VaultZipExporter.fileEntries(root), cache, LocalDate.of(2026, 12, 4))

            assertEquals("Syntax Vault 2026-12-04.zip", zip.name)
            assertTrue(zip.length() > 0)
            ZipFile(zip).use { archive ->
                val names = archive.entries().toList().map { it.name }.toSet()
                assertEquals(setOf("workouts/2026-12-01_0900.workout.md", "next.md", ".syntax/config.yaml"), names)
                val workout = archive.getEntry("workouts/2026-12-01_0900.workout.md")
                assertEquals("# Push\n", archive.getInputStream(workout).readBytes().decodeToString())
            }
        } finally {
            root.deleteRecursively()
            cache.deleteRecursively()
        }
    }

    @Test
    fun exportReplacesThePreviousArchive() {
        val root = Files.createTempDirectory("vault").toFile()
        val cache = Files.createTempDirectory("cache").toFile()
        try {
            File(root, "next.md").writeText("x")
            VaultZipExporter.export(VaultZipExporter.fileEntries(root), cache, LocalDate.of(2026, 1, 1))
            VaultZipExporter.export(VaultZipExporter.fileEntries(root), cache, LocalDate.of(2026, 1, 2))
            val left = File(cache, VaultZipExporter.EXPORT_DIRECTORY).list()?.toList()
            assertEquals(listOf("Syntax Vault 2026-01-02.zip"), left)
        } finally {
            root.deleteRecursively()
            cache.deleteRecursively()
        }
    }

    @Test
    fun exportFailsWhenAnEntryCannotBeOpened() {
        val cache = Files.createTempDirectory("cache").toFile()
        try {
            val entries = sequenceOf(
                VaultZipEntry("next.md") { "# Next\n".byteInputStream() },
                VaultZipEntry("workouts/unreadable.workout.md") { null },
            )
            val failure = assertThrows(IOException::class.java) {
                VaultZipExporter.export(entries, cache, LocalDate.of(2026, 12, 4))
            }
            assertTrue(failure.message.orEmpty().contains("workouts/unreadable.workout.md"))
            assertEquals(emptyList<String>(), File(cache, VaultZipExporter.EXPORT_DIRECTORY).list()?.toList())
        } finally {
            cache.deleteRecursively()
        }
    }
}
