package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.RustWorkoutSdk
import com.yuanjiasu.syntax.domain.WorkoutSdk
import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.HeadingView
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.RecoveryJournal
import com.yuanjiasu.syntax.vault.SafDocument
import com.yuanjiasu.syntax.vault.VaultFile
import com.yuanjiasu.syntax.vault.VaultRepository
import com.yuanjiasu.syntax.vault.VaultStorage
import com.yuanjiasu.syntax.vault.bytes
import com.yuanjiasu.syntax.vault.safSnapshotEntries
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException

class VaultSnapshotTest {
    @get:Rule val temp = TemporaryFolder()

    @Test fun safSnapshotListsTheWorkoutDirectoryOnceAndOpensHandlesDirectly() {
        val count = 1_400
        val storage = FakeSaf(FileVaultStorage(temp.newFolder()))
        repeat(count) { storage.add("$it.workout.md", "Title $it", 1) }
        val sdk = CountingSdk()
        val repo = repository(storage, sdk)

        assertEquals(count, repo.snapshot().history.workouts.size)
        assertEquals(1, storage.listings)
        assertEquals(count, storage.opens)
        assertEquals(count, sdk.parses)

        assertEquals(count, repo.snapshot().history.workouts.size)
        assertEquals(2, storage.listings)
        assertEquals(count, storage.opens)
        assertEquals(count, sdk.parses)
    }

    @Test fun snapshotsRetryTransientReadsAndParseOnlyChangedFiles() {
        val storage = FakeSaf(FileVaultStorage(temp.newFolder()))
        storage.add("one.workout.md", "One", 1)
        storage.add("two.workout.md", "Two", 1)
        storage.add("blocked.workout.md", "Blocked", 1)
        storage.blocked = "blocked.workout.md"
        val sdk = CountingSdk()
        val repo = repository(storage, sdk)

        val cold = repo.snapshot()
        assertEquals(2, cold.history.workouts.size)
        assertEquals(listOf("workouts/blocked.workout.md"), cold.skipped)
        assertEquals(3, storage.opens)
        assertEquals(2, sdk.parses)

        storage.blocked = null
        storage.add("one.workout.md", "New", 2)
        storage.remove("two.workout.md")
        val updated = repo.snapshot()
        assertEquals(setOf("New", "Blocked"), updated.history.workouts.map { it.title }.toSet())
        assertEquals(emptyList<String>(), updated.skipped)
        assertEquals(5, storage.opens)
        assertEquals(4, sdk.parses)

        assertEquals(2, repo.snapshot().history.workouts.size)
        assertEquals(5, storage.opens)
        assertEquals(4, sdk.parses)
    }

    @Test fun fileStorageSnapshotsReuseMetadataAndNoticeSameSizeEdits() {
        val root = temp.newFolder()
        val storage = FileVaultStorage(root)
        val sdk = CountingSdk()
        val repo = repository(storage, sdk)
        val path = "workouts/one.workout.md"
        storage.create(path, "One".bytes())

        assertEquals("One", repo.snapshot().history.workouts.single().title)
        assertEquals("One", repo.snapshot().history.workouts.single().title)
        assertEquals(1, sdk.parses)

        val file = File(root, path)
        val modified = file.lastModified()
        file.writeText("New")
        check(file.setLastModified(modified + 5_000))
        assertEquals("New", repo.snapshot().history.workouts.single().title)
        assertEquals(2, sdk.parses)
    }

    private fun repository(storage: VaultStorage, sdk: WorkoutSdk) =
        VaultRepository(storage, sdk, RecoveryJournal(temp.newFolder(), sdk))

    private class CountingSdk : WorkoutSdk by RustWorkoutSdk {
        var parses = 0
            private set

        override fun parse(text: String): DocumentView {
            parses++
            return DocumentView(
                text, EditabilityView.EDITABLE, emptyList(),
                HeadingView("2026-06-01", text), emptyList(), emptyList(),
            )
        }
    }

    private class FakeSaf(private val backing: VaultStorage) : VaultStorage by backing {
        private data class File(val body: String, val modified: Long)
        private val files = linkedMapOf<String, File>()
        var listings = 0
            private set
        var opens = 0
            private set
        var blocked: String? = null

        fun add(name: String, body: String, modified: Long) {
            files[name] = File(body, modified)
        }

        fun remove(name: String) {
            files.remove(name)
        }

        override fun snapshotEntries(directory: String): List<VaultFile> {
            if (directory != "workouts") return backing.snapshotEntries(directory)
            return safSnapshotEntries(
                directory,
                children = {
                    listings++
                    files.map { (name, file) ->
                        SafDocument(name, name, false, file.modified, file.body.bytes().size.toLong())
                    }
                },
                read = { handle ->
                    opens++
                    if (blocked == handle) throw IOException("Temporarily unavailable")
                    files.getValue(handle).body.bytes()
                },
            )
        }
    }
}
