package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.ActiveWorkoutEditor
import com.yuanjiasu.syntax.domain.PlannedExercise
import com.yuanjiasu.syntax.domain.RustWorkoutSdk
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.RecoveryJournal
import com.yuanjiasu.syntax.vault.VaultRepository
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.time.Instant

class ReplaceExerciseTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val start = Instant.parse("2026-12-01T10:00:00Z")
    private lateinit var repo: VaultRepository

    @Before fun setup() {
        assumeTrue("Set SYNTAX_SDK_HOST_LIBS to the host SDK directory", !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank())
        val storage = FileVaultStorage(temp.newFolder())
        repo = VaultRepository(storage, sdk, RecoveryJournal(temp.newFolder(), sdk))
    }

    @Test fun replacingAnEmptyExerciseRenamesItAndPlansTheNewMode() {
        val workout = workout()
        val plankId = workout.exercises[1].id
        val replaced = editor.replace(workout, 1, PlannedExercise("Squat", SetMode.Strength))

        assertEquals(listOf("Bench Press", "Squat"), replaced.document.exercises.map { it.name })
        assertEquals(plankId, replaced.exercises[1].id)
        assertEquals(SetMode.Strength, replaced.exercises[1].mode)
        assertEquals(4, replaced.exercises[1].rows.size)
        assertNull(replaced.exercises[1].target)
        assertEquals(workout.exercises[0], replaced.exercises[0])
    }

    @Test fun replacingALoggedExerciseDropsItsSetsAndResetsTheDraft() {
        val workout = workout()
        val bench = workout.exercises[0]
        val logged = editor.log(workout, 0, bench.rows.first().id, WeightUnit.Kg, loggedAt = { start })
        assertEquals(1, logged.document.exercises[0].sets.size)

        val replaced = editor.replace(logged, 0, PlannedExercise("Deadlift", SetMode.Strength))

        assertEquals("Deadlift", replaced.document.exercises[0].name)
        assertTrue(replaced.document.exercises[0].sets.isEmpty())
        assertFalse(replaced.document.formatted.contains("60kg × 5"))
        assertEquals(bench.id, replaced.exercises[0].id)
        assertEquals(4, replaced.exercises[0].rows.size)
        assertTrue(replaced.exercises[0].rows.all { it.first.isEmpty() && it.second.isEmpty() })
        assertNull(replaced.exercises[0].target)
        assertEquals(logged.exercises[1], replaced.exercises[1])
    }

    private fun workout(): ActiveWorkout = repo.start("Gym", listOf(
        PlannedExercise("Bench Press", SetMode.Strength, "4×5 @ 60kg"),
        PlannedExercise("Plank", SetMode.Timed, "3×60s"),
    ), null, start)
}
