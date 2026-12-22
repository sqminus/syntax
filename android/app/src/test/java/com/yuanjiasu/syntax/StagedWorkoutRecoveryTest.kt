package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.*
import com.yuanjiasu.syntax.vault.*
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.time.Instant

/** Exercises the private pre-log draft and the real SDK checkpoint path without an Activity. */
class StagedWorkoutRecoveryTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val now = Instant.parse("2026-12-01T10:00:00Z")
    private lateinit var logs: File
    private lateinit var drafts: File
    private lateinit var vault: FileVaultStorage

    @Before fun setup() {
        assumeTrue("Set SYNTAX_SDK_HOST_LIBS to the host SDK directory",
            !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank())
        logs = temp.newFolder()
        drafts = temp.newFolder()
        vault = FileVaultStorage(temp.newFolder())
    }

    private fun journal() = RecoveryJournal(logs, sdk, drafts)

    @Test fun stagedInputSurvivesRecreationWithoutStartingTheClockOrCreatingHistory() {
        val journal = journal()
        val repo = VaultRepository(vault, sdk, journal)
        val empty = repo.start("Workout", emptyList(), null, now).also(journal::remember)
        assertNull(journal.loadDraft(vault.id))
        assertTrue(drafts.list()!!.isEmpty())
        val picked = CatalogFixture.chinese.index(CatalogFixture.exercises).search("平板卧推").first()
        val planned = editor.append(empty, listOf(
            PlannedExercise(picked.name, picked.mode), PlannedExercise("周一卧推", SetMode.Strength),
        ))
        val named = editor.sessionNote(editor.rename(planned, "周一卧推"), "今天不加重量")
        val staged = repo.active.checkpoint(empty, named)
        val row = staged.exercises.first().rows.first().id
        val typed = staged.updateInput(0, row) {
            it.copy(first = "62.50", second = "8", firstEntered = true, secondEntered = true,
                note = "底部停一秒", rpe = 8.5, massUnit = WeightUnit.Kg)
        }
        journal.remember(typed)
        val privateFile = drafts.listFiles()!!.single()
        val bytes = privateFile.readBytes()

        val restarted = journal()
        val reopened = VaultRepository(vault, sdk, restarted)
        val restored = requireNotNull(restarted.loadDraft(vault.id))
        assertTrue(restored.isStaged)
        assertNull(restored.startedAt)
        assertEquals(0L, restored.elapsedSeconds(now.plusSeconds(600)))
        assertEquals(typed.id, restored.id)
        assertEquals(typed.path, restored.path)
        assertEquals("周一卧推", restored.title)
        assertEquals("今天不加重量", restored.document.sessionNote)
        assertEquals(typed.exercises, restored.exercises)
        val english = CatalogLanguage.English.name(picked)
        assertEquals(listOf(english, "周一卧推"), restored.document.exercises.map { it.name })
        assertNull(reopened.active.flush(restored))
        assertArrayEquals(bytes, privateFile.readBytes())
        assertTrue(logs.list()!!.isEmpty())
        assertTrue(vault.list("workouts").isEmpty())
        assertThrows(IllegalStateException::class.java) { reopened.start("New", emptyList(), null, now) }
        assertThrows(IllegalArgumentException::class.java) { reopened.prepareFinish(restored, now) }

        val firstLog = now.plusSeconds(600)
        val logged = editor.log(restored, 0, row, WeightUnit.Kg, loggedAt = { firstLog })
        val committed = reopened.active.checkpoint(restored, logged)
        assertFalse(privateFile.exists())
        assertTrue(vault.list("workouts").isEmpty())
        val checkpoint = requireNotNull(journal().loadDraft(vault.id))
        assertEquals(firstLog, checkpoint.startedAt)
        assertFalse(checkpoint.isStaged)
        assertEquals(committed.id, checkpoint.id)
        assertEquals("底部停一秒", checkpoint.document.exercises.first().sets.single().note)
        reopened.active.flush(checkpoint)
        assertEquals(listOf(restored.path), vault.list("workouts"))
        assertTrue(reopened.snapshot().history.workouts.isEmpty())
        val result = reopened.publish(reopened.prepareFinish(checkpoint, firstLog.plusSeconds(60)))
        restarted.clear(vault.id)
        assertEquals(60.0, result.entry.duration!!, 0.0)
        assertEquals("62.5 kg × 8", result.entry.document.exercises.single().sets.single().label(WeightUnit.Kg))
        assertEquals(1, reopened.snapshot().history.workouts.size)
        assertNull(journal().loadDraft(vault.id))
    }

    @Test fun closingOneVaultDraftDoesNotTouchAnotherDraftPlanOrExternalRevision() {
        val other = object : VaultStorage by FileVaultStorage(temp.newFolder()) {
            override val id = "content://test/tree/other"
        }
        val journal = journal()
        val repo = VaultRepository(vault, sdk, journal)
        val next = "# Push\n## Exercises\n- Bench Press\n".bytes()
        vault.create("next.md", next)
        val plan = listOf(PlannedExercise("Bench Press", SetMode.Strength))
        val first = repo.start("A", plan, next.digest(), now).also(journal::remember)
        val second = VaultRepository(other, sdk, journal).start("B", plan, null, now).also(journal::remember)
        val external = "# External\n".bytes()
        vault.create(first.path, external)
        repo.active.discard(first.copy(id = "stale"))
        assertEquals(first.id, journal().loadDraft(vault.id)?.id)
        repo.active.discard(first)
        assertNull(journal().loadDraft(vault.id))
        assertEquals(second.id, journal().loadDraft(other.id)?.id)
        assertArrayEquals(external, vault.read(first.path))
        assertArrayEquals(next, vault.read("next.md"))
        assertTrue(logs.list()!!.isEmpty())
    }

    @Test fun titleOrNoteOnlySurvivesUntilExplicitClose() {
        val journal = journal()
        val repo = VaultRepository(vault, sdk, journal)
        for (changeTitle in listOf(true, false)) {
            val empty = repo.start("Workout", emptyList(), null, now)
            val edited = if (changeTitle) editor.rename(empty, "周一卧推")
                else editor.sessionNote(empty, "先热身，再加重量")
            repo.active.checkpoint(empty, edited)
            val restored = requireNotNull(journal().loadDraft(vault.id))
            assertEquals(edited.title, restored.title)
            assertEquals(edited.document.sessionNote, restored.document.sessionNote)
            assertFalse(restored.canFinish)
            assertNull(restored.startedAt)
            repo.active.discard(restored)
            assertNull(journal().loadDraft(vault.id))
            assertTrue(drafts.list()!!.isEmpty())
            assertTrue(logs.list()!!.isEmpty())
            assertTrue(vault.list("workouts").isEmpty())
        }
    }

    @Test fun damagedPrivateDraftDoesNotBlockFirstLogOrClear() {
        val journal = journal()
        val repo = VaultRepository(vault, sdk, journal)
        val staged = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, now)
        journal.remember(staged)
        val file = drafts.listFiles()!!.single()
        file.writeText("{")
        assertNull(journal().loadDraft(vault.id))
        val row = staged.exercises.single().rows.first().id
        val ready = staged.updateInput(0, row) { it.copy(first = "40", second = "6") }
        val logged = editor.log(ready, 0, row, WeightUnit.Kg, loggedAt = { now })
        val checkpoint = repo.active.checkpoint(staged, logged)
        assertEquals(checkpoint.id, journal().loadDraft(vault.id)?.id)
        repo.active.discard(checkpoint)
        assertNull(journal().loadDraft(vault.id))
        assertEquals("{", file.readText())
        assertTrue(vault.list("workouts").isEmpty())
    }

    @Test fun interruptedFirstLogCannotResurrectAPreLogDraft() {
        val journal = journal()
        val repo = VaultRepository(vault, sdk, journal)
        val staged = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, now)
        journal.remember(staged)
        val file = drafts.listFiles()!!.single()
        val bytes = file.readBytes()
        val row = staged.exercises.single().rows.first().id
        val ready = staged.updateInput(0, row) { it.copy(first = "20", second = "8") }
        val logged = editor.log(ready, 0, row, WeightUnit.Kg, loggedAt = { now })
        repo.active.checkpoint(staged, logged)
        file.writeBytes(bytes) // Simulate a crash between the durable first log and draft cleanup.
        val restored = requireNotNull(journal().loadDraft(vault.id))
        assertEquals(now, restored.startedAt)
        assertTrue(restored.canFinish)
        repo.active.discard(restored)
        assertNull(journal().loadDraft(vault.id))
        assertTrue(drafts.list()!!.isEmpty())
    }
}
