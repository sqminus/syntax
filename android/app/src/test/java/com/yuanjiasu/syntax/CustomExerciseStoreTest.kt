package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.CustomExerciseDraft
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.ExerciseKind
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.vault.CustomExerciseStore
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.VaultConflict
import com.yuanjiasu.syntax.vault.bytes
import com.yuanjiasu.syntax.vault.digest
import com.yuanjiasu.syntax.vault.utf8
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CustomExerciseStoreTest {
    @get:Rule val temporary = TemporaryFolder()
    private val draft = CustomExerciseDraft("Tempo Curl", ExerciseKind.Isolation, SetMode.Strength,
        listOf("biceps"), listOf("forearms"), listOf("dumbbell", "bench"), listOf("Lower slowly."))

    @Test fun createEditAndDeleteUseTheSharedArrayFormat() {
        val storage = FileVaultStorage(temporary.newFolder())
        val store = CustomExerciseStore(storage)
        store.save(draft, null, null)

        val created = requireNotNull(storage.read("exercises.json"))
        val row = JSONArray(created.utf8()).getJSONObject(0)
        assertEquals("tempo-curl", row.getString("id"))
        assertTrue(row.getBoolean("custom"))
        assertEquals("isolation", row.getString("type"))
        assertEquals("biceps", row.getJSONArray("primaryMuscles").getString(0))
        assertEquals("forearms", row.getJSONArray("secondaryMuscles").getString(0))
        assertEquals("bench", row.getJSONArray("equipment").getString(1))
        row.put("tags", JSONArray(listOf("keep")))
        val revised = JSONArray().put(row).toString().bytes()
        storage.replace("exercises.json", revised, created.digest())

        store.save(draft.copy(name = "Paused Curl", mode = SetMode.Timed), "Tempo Curl", revised.digest())
        val edited = requireNotNull(storage.read("exercises.json"))
        val exercise = Exercise.custom(edited.utf8()).single()
        assertEquals("Paused Curl", exercise.name)
        assertEquals("arms", exercise.group)
        assertEquals(SetMode.Timed, exercise.mode)
        assertEquals(listOf("Tempo Curl"), exercise.aliases)
        assertEquals(listOf("Lower slowly."), exercise.instructions)
        val editedRow = JSONArray(edited.utf8()).getJSONObject(0)
        assertEquals("tempo-curl", editedRow.getString("id"))
        assertEquals("keep", editedRow.getJSONArray("tags").getString(0))

        store.delete("Paused Curl", edited.digest())
        assertEquals("[]", storage.read("exercises.json")?.utf8())
    }

    @Test fun cardioAndTimedExercisesCanBeSavedWithoutPrimaryMuscles() {
        val storage = FileVaultStorage(temporary.newFolder())
        val store = CustomExerciseStore(storage)
        val run = draft.copy(name = "Park Run", kind = ExerciseKind.Cardio, mode = SetMode.Cardio,
            primary = emptyList(), secondary = emptyList())
        val hold = run.copy(name = "Wall Hold", kind = ExerciseKind.Timed, mode = SetMode.Timed)
        store.save(run, null, null)
        store.save(hold, null, requireNotNull(storage.read(CustomExerciseStore.path)).digest())

        val exercises = Exercise.custom(requireNotNull(storage.read(CustomExerciseStore.path)).utf8())
        assertEquals(listOf(ExerciseKind.Cardio, ExerciseKind.Timed), exercises.map { it.kind })
        assertEquals(listOf(SetMode.Cardio, SetMode.Timed), exercises.map { it.mode })
        assertTrue(exercises.all { it.primary.isEmpty() })
    }

    @Test fun deltsAreAcceptedAndGroupedAsShoulders() {
        val storage = FileVaultStorage(temporary.newFolder())
        val store = CustomExerciseStore(storage)
        store.save(draft.copy(name = "Cable Raise", primary = listOf("delts")), null, null)

        val exercise = Exercise.custom(requireNotNull(storage.read(CustomExerciseStore.path)).utf8()).single()
        assertEquals("shoulders", exercise.group)
    }

    @Test fun staleEditorCannotReplaceOrDeleteANewerVersion() {
        val storage = FileVaultStorage(temporary.newFolder())
        val store = CustomExerciseStore(storage)
        store.save(draft, null, null)
        val original = requireNotNull(storage.read("exercises.json")).digest()
        store.save(draft.copy(instructions = listOf("Updated elsewhere")), draft.name, original)

        assertThrows(VaultConflict::class.java) { store.delete(draft.name, original) }
        assertThrows(VaultConflict::class.java) { store.save(draft, draft.name, original) }
        val latest = requireNotNull(storage.read("exercises.json")).utf8()
        assertEquals(listOf("Updated elsewhere"), Exercise.custom(latest).single().instructions)
    }
}
