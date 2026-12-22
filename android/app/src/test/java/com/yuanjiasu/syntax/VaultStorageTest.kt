package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.vault.ArchiveResult
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.VaultConflict
import com.yuanjiasu.syntax.vault.bytes
import com.yuanjiasu.syntax.vault.digest
import com.yuanjiasu.syntax.vault.utf8
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.charset.CharacterCodingException
import java.nio.file.Files

class VaultStorageTest {
    @get:Rule val temp = TemporaryFolder()

    @Test fun roundTripsUtf8AndCrlfExactly() {
        val storage = FileVaultStorage(temp.newFolder())
        val data = "# 2026-12-01 推日 🏋\r\n\r\n## 深蹲\r\n- 50kg × 5\r\n".bytes()
        storage.create("workouts/push.workout.md", data)
        assertEquals(listOf("workouts/push.workout.md"), storage.list("workouts"))
        assertArrayEquals(data, storage.read("workouts/push.workout.md"))
        assertEquals(data.utf8(), storage.read("workouts/push.workout.md")!!.utf8())
    }

    @Test fun reportsMissingFoldersAndFiles() {
        val storage = FileVaultStorage(temp.newFolder())
        assertTrue(storage.list("workouts").isEmpty())
        assertNull(storage.read("next.md"))
        assertNull(storage.read("workouts/missing.workout.md"))
    }

    @Test fun createRefusesReplacement() {
        val storage = FileVaultStorage(temp.newFolder())
        storage.create("programs/day.md", byteArrayOf(1))
        assertThrows(VaultConflict::class.java) { storage.create("programs/day.md", byteArrayOf(2)) }
        assertArrayEquals(byteArrayOf(1), storage.read("programs/day.md"))
        assertEquals(listOf("programs/day.md"), storage.list("programs"))
    }

    @Test fun archiveIsIdempotentAndPreservesEveryByte() {
        val storage = FileVaultStorage(temp.newFolder())
        val data = "first\r\nsecond\r\n".bytes()
        storage.create("next.md", data)
        repeat(2) {
            assertEquals(ArchiveResult.ARCHIVED, storage.archive("next.md", ".next-archived.md", data.digest()))
            assertNull(storage.read("next.md"))
            assertArrayEquals(data, storage.read(".next-archived.md"))
        }
    }

    @Test fun archiveLeavesConcurrentEditInPlace() {
        val storage = FileVaultStorage(temp.newFolder())
        storage.create("next.md", "new".bytes())
        assertEquals(ArchiveResult.CHANGED, storage.archive("next.md", ".archive.md", "old".bytes().digest()))
        assertEquals("new", storage.read("next.md")!!.utf8())
        assertNull(storage.read(".archive.md"))
    }

    @Test fun archiveRefusesAnExistingDifferentBackup() {
        val storage = FileVaultStorage(temp.newFolder())
        val data = "old".bytes()
        storage.create("next.md", data)
        storage.create(".archive.md", "unrelated".bytes())
        assertThrows(VaultConflict::class.java) { storage.archive("next.md", ".archive.md", data.digest()) }
        assertArrayEquals(data, storage.read("next.md"))
        assertEquals("unrelated", storage.read(".archive.md")!!.utf8())
    }

    @Test fun rejectsTraversalAndSymlinks() {
        val folder = temp.newFolder()
        val storage = FileVaultStorage(folder)
        val elsewhere = temp.newFolder()
        Files.createSymbolicLink(File(folder, "escape").toPath(), elsewhere.toPath())
        assertThrows(IllegalArgumentException::class.java) { storage.read("../secret.md") }
        assertThrows(IllegalArgumentException::class.java) { storage.create("escape/secret.md", byteArrayOf(1)) }
        assertFalse(File(elsewhere, "secret.md").exists())
    }

    @Test fun malformedUtf8IsNeverSilentlyReplaced() {
        assertThrows(CharacterCodingException::class.java) { byteArrayOf(0xC3.toByte(), 0x28).utf8() }
    }
}
