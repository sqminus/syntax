package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ActiveWorkoutEditor
import com.yuanjiasu.syntax.domain.PlannedExercise
import com.yuanjiasu.syntax.domain.RustWorkoutSdk
import com.yuanjiasu.syntax.domain.SavedWorkoutEdit
import com.yuanjiasu.syntax.domain.SetAnnotation
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.durationInputSeconds
import com.yuanjiasu.syntax.domain.sessionNote
import com.yuanjiasu.syntax.domain.updateInput
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.RecoveryJournal
import com.yuanjiasu.syntax.vault.VaultRepository
import com.yuanjiasu.syntax.vault.VaultStorage
import com.yuanjiasu.syntax.vault.bytes
import com.yuanjiasu.syntax.vault.digest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.time.Instant
import java.time.LocalDate

class SavedWorkoutEditTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val source = """
        # 2026-06-02 Annotations

        duration: 45min

        ## Bench Press
        - 40kg × 10 *warmup*
        - 80kg × 3 @RPE9 "top set"

        ## Row
        - 60kg × 8

        > Blockquote session note.

        ---
        *syntax*

    """.trimIndent()

    @Before fun sdk() {
        assumeTrue(!System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank())
    }

    private fun SavedWorkoutEdit.text(from: String = source) = apply(from, sdk).formatted

    @Test fun notesAreReplacedClearedAndAddedWithoutTouchingSets() {
        val replaced = SavedWorkoutEdit.SetNote("Felt strong\nSlept well").text()
        assertEquals(source.replace("> Blockquote session note.\n", "> Felt strong\n> Slept well\n"), replaced)
        val cleared = SavedWorkoutEdit.SetNote(" ").text()
        assertNull(sdk.parse(cleared).sessionNote)
        assertEquals(sdk.parse(source).exercises, sdk.parse(cleared).exercises)
        val added = SavedWorkoutEdit.SetNote("Fresh").apply(cleared, sdk)
        assertEquals("Fresh", added.sessionNote)
        assertEquals(sdk.parse(source).exercises, added.exercises)
    }

    @Test fun dateAndDurationChangeOnlyTheirLines() {
        val dated = SavedWorkoutEdit.SetDate(LocalDate.parse("2026-06-05")).text()
        assertEquals(source.replace("# 2026-06-02 Annotations", "# 2026-06-05 Annotations"), dated)
        assertEquals(source.replace("duration: 45min", "duration: 3600s"), SavedWorkoutEdit.SetDuration(3600).text())
        val undated = SavedWorkoutEdit.SetDuration(60).text("# 2026-06-02 A\n\n## Row\n- 60kg × 8\n")
        assertEquals("duration: 60s", undated.lines()[1])
        assertEquals(5400L, durationInputSeconds("90"))
        assertEquals(5400L, durationInputSeconds("1:30"))
        assertEquals(5400L, durationInputSeconds("1h 30min"))
        assertNull(durationInputSeconds("0"))
    }

    @Test fun movingAnExerciseKeepsTheNoteAndFooterInPlace() {
        val moved = SavedWorkoutEdit.ArrangeExercises(listOf(1, 0)).text()
        assertEquals("""
            # 2026-06-02 Annotations

            duration: 45min

            ## Row
            - 60kg × 8

            ## Bench Press
            - 40kg × 10 *warmup*
            - 80kg × 3 @RPE9 "top set"

            > Blockquote session note.

            ---
            *syntax*

        """.trimIndent(), moved)
        assertEquals(source, SavedWorkoutEdit.ArrangeExercises(listOf(1, 0)).text(moved))
    }

    @Test fun rearrangingSavedWorkoutWritesTheFinalPermutationOnce() {
        val file = FileVaultStorage(temp.newFolder())
        var writes = 0
        val storage = object : VaultStorage by file {
            override fun replace(path: String, bytes: ByteArray, expected: String) {
                writes++
                file.replace(path, bytes, expected)
            }
        }
        val repo = VaultRepository(storage, sdk, RecoveryJournal(temp.newFolder(), sdk))
        val first = "## Bench Press\n- 40kg × 10 *warmup*\n- 80kg × 3 @RPE9 \"top set\""
        val second = "## Row\n- 60kg × 8"
        val third = "## Bench Press\n- 75kg × 5"
        val workout = source.replace(second, "$second\n\n$third")
        val path = "workouts/2026-06-02.workout.md"
        storage.create(path, workout.bytes())
        val entry = WorkoutEntry(path, sdk.parse(workout), workout.bytes().digest())

        assertThrows(IllegalArgumentException::class.java) {
            repo.editWorkout(entry, SavedWorkoutEdit.ArrangeExercises(listOf(2, 2, 0))::apply)
        }
        repo.editWorkout(entry, SavedWorkoutEdit.ArrangeExercises(listOf(0, 1, 2))::apply)
        assertEquals(0, writes)

        val saved = repo.editWorkout(entry, SavedWorkoutEdit.ArrangeExercises(listOf(2, 0, 1))::apply)
        assertEquals(1, writes)
        val expected = workout.replace("$first\n\n$second\n\n$third", "$third\n\n$first\n\n$second")
        assertEquals(expected, storage.read(path)?.decodeToString())
        assertEquals(entry.document.sessionNote, saved.document.sessionNote)
    }

    @Test fun rearrangingKeepsCrLfAndAnUnterminatedLastLine() {
        val header = "# 2026-06-02 Bench Press\r\n\r\n"
        val bench = "## Bench Press\r\n- 40kg × 10"
        val row = "## Row\r\n- 60kg × 8"
        val moved = SavedWorkoutEdit.ArrangeExercises(listOf(1, 0)).text("$header$bench\r\n\r\n$row")
        assertEquals("$header$row\r\n\r\n$bench", moved)
    }

    @Test fun setsAndExercisesAreEditedThroughTheSdk() {
        val unit = WeightUnit.Kg
        val spec = SetInput(first = "85", second = "2", rpe = 9.5, note = "grind").spec(SetMode.Strength, unit)
        val added = SavedWorkoutEdit.AddSet(0, spec).apply(source, sdk)
        val set = added.exercises[0].sets.last()
        assertEquals(9.5, set.rpe!!, 0.0)
        assertEquals("grind", set.note)
        val edited = SavedWorkoutEdit.EditSet(0, set, SetInput(first = "87.5", second = "2").editedSpec(set, unit))
            .apply(added.formatted, sdk)
        assertEquals("grind", edited.exercises[0].sets.last().note)
        val deleted = SavedWorkoutEdit.DeleteSet(0, set.index).apply(edited.formatted, sdk)
        assertEquals(source, deleted.formatted)

        val appended = SavedWorkoutEdit.AddExercises(listOf("Curl")).apply(source, sdk)
        assertEquals(listOf("Bench Press", "Row", "Curl"), appended.exercises.map { it.name })
        assertEquals("> Blockquote session note.", appended.formatted.lines().first { it.startsWith(">") })
        val replaced = SavedWorkoutEdit.ReplaceExercise(1, "Pendlay Row").apply(source, sdk)
        assertEquals(sdk.parse(source).exercises[1].sets, replaced.exercises[1].sets)
        val removed = SavedWorkoutEdit.RemoveExercise(0).apply(source, sdk)
        assertEquals(listOf("Row"), removed.exercises.map { it.name })
        assertEquals("Blockquote session note.", removed.sessionNote)
    }

    @Test fun activeSetsKeepRpeNotesAndTheSessionNoteThroughRecovery() {
        val storage = FileVaultStorage(temp.newFolder())
        val journal = RecoveryJournal(temp.newFolder(), sdk)
        val repo = VaultRepository(storage, sdk, journal)
        val editor = ActiveWorkoutEditor(sdk)
        val start = Instant.parse("2026-12-01T10:00:00Z")
        val workout = repo.start("Gym", listOf(PlannedExercise("Squat", SetMode.Strength)), null, start)
        val row = workout.exercises.single().rows.first().id
        val annotated = workout.updateInput(0, row) {
            it.copy(first = "100", second = "5", rpe = 8.0, note = SetAnnotation.cleanNote("belt \"on\"\nfast"))
        }
        journal.save(annotated)
        val restored = requireNotNull(journal.load(storage.id))
        assertEquals(SetAnnotation(8.0, "belt 'on' fast"), SetAnnotation.of(restored.exercises.single().rows.first()))
        val logged = editor.log(restored, 0, row, WeightUnit.Kg) { start }
        val set = logged.document.exercises.single().sets.single()
        assertEquals(SetAnnotation(8.0, "belt 'on' fast"), SetAnnotation.of(set))
        val changed = editor.annotateLogged(logged, 0, set, SetAnnotation(9.0, null))
        assertEquals(SetAnnotation(9.0, null), SetAnnotation.of(changed.document.exercises.single().sets.single()))
        val noted = editor.sessionNote(changed, "Hips tight")
        assertEquals("Hips tight", noted.document.sessionNote)
        assertEquals(changed.document.exercises, noted.document.exercises)
        val finished = repo.publish(repo.prepareFinish(noted, start.plusSeconds(600))).entry
        assertEquals("Hips tight", finished.document.sessionNote)
        assertEquals(9.0, finished.document.exercises.single().sets.single().rpe!!, 0.0)
    }
}
