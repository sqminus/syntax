package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.*
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.vault.*
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.time.Instant

class AndroidParityTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val start = Instant.parse("2026-12-01T10:00:00Z")
    private lateinit var storage: FileVaultStorage
    private lateinit var journal: RecoveryJournal
    private lateinit var repo: VaultRepository

    @Before fun setup() {
        assumeTrue("Set SYNTAX_SDK_HOST_LIBS to the host SDK directory", !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank())
        storage = FileVaultStorage(temp.newFolder())
        journal = RecoveryJournal(temp.newFolder(), sdk)
        repo = VaultRepository(storage, sdk, journal)
    }

    @Test fun zeroSetDraftCanCloseWithoutAnyVaultOrRecoveryFiles() {
        val plan = plan()
        val staged = stage(plan)
        val renamed = repo.active.checkpoint(staged, editor.rename(staged, "New title"))
        assertTrue(renamed.isStaged)
        assertNull(repo.active.flush(renamed))
        assertNull(journal.load(storage.id))
        assertEquals(emptyList<String>(), storage.list("workouts"))
        repo.active.discard(renamed)
        assertEquals(emptyList<String>(), storage.list("workouts"))
        assertEquals(plan.digest, storage.read("next.md")?.digest())
    }

    @Test fun stagePrefillsHyroxTargetsAndPublishesItsNoteOnTheFirstSet() {
        val staged = stage(plan())
        assertEquals(listOf(2, 3, 1), staged.exercises.map { it.rows.size })
        assertEquals(listOf(SetMode.LoadedDistance, SetMode.Timed, SetMode.Cardio), staged.exercises.map { it.mode })
        assertEquals("100", staged.exercises[0].rows[0].first)
        assertEquals("20", staged.exercises[0].rows[0].distance)
        assertEquals("1:00", staged.exercises[1].rows[0].second)
        assertEquals("400", staged.exercises[2].rows[0].first)
        assertEquals(DistanceUnit.Metres, staged.distanceUnit(2))

        val invalid = staged.updateInput(0, staged.exercises[0].rows[0].id) { it.copy(distance = "bad") }
        assertThrows(IllegalArgumentException::class.java) { log(invalid, 0) }
        assertNull(storage.read(staged.path))
        assertNull(journal.load(storage.id))

        val checkpoint = repo.active.checkpoint(staged, log(staged, 0))
        assertNull(storage.read(staged.path))
        val recovered = requireNotNull(journal.load(storage.id))
        assertEquals(recovered.exercises, checkpoint.exercises)
        assertEquals(repo.active.flush(recovered), repo.active.flush(recovered))
        val markdown = requireNotNull(storage.read(staged.path)).utf8()
        assertTrue(markdown.contains("> Keep the first round easy"))
        assertTrue(markdown.contains("20m × 0:00 @100kg"))
        assertEquals("in-progress", sdk.parse(markdown).meta("status"))
        assertTrue(repo.snapshot().history.workouts.isEmpty())

        val prepared = repo.prepareFinish(recovered, start.plusSeconds(60))
        val published = repo.publish(prepared)
        assertEquals(ArchiveResult.ARCHIVED, published.nextArchive)
        assertEquals(staged.path, published.entry.path)
        assertEquals("Keep the first round easy", repo.snapshot().history.workouts.single().document.sessionNote)
    }

    @Test fun materializedEditsReplayAndDiscardDoesNotExposeAnActiveWorkout() {
        val staged = stage(plan())
        val first = repo.active.checkpoint(staged, log(staged, 0))
        val firstHash = repo.active.flush(first)
        val second = repo.active.checkpoint(first, log(first, 1))
        val recovered = requireNotNull(journal.load(storage.id))
        assertEquals(firstHash, storage.read(second.path)?.digest())
        val secondHash = repo.active.flush(recovered)
        assertNotEquals(firstHash, secondHash)
        assertEquals(secondHash, storage.read(second.path)?.digest())
        repo.active.discard(recovered)
        assertNull(storage.read(first.path))
        assertNull(journal.load(storage.id))
        assertTrue(repo.snapshot().history.workouts.isEmpty())
    }

    @Test fun checkpointCannotOverwriteOrDiscardAnExternalRevision() {
        val staged = stage(plan())
        val first = repo.active.checkpoint(staged, log(staged, 0))
        val existing = "# Different workout\n".bytes()
        storage.create(first.path, existing)
        assertThrows(VaultConflict::class.java) { repo.active.flush(first) }
        assertThrows(VaultConflict::class.java) { repo.active.discard(first) }
        assertArrayEquals(existing, storage.read(first.path))
        assertNotNull(journal.load(storage.id))
    }

    @Test fun legacyDraftsWithoutStatusKeepTheirFinishOnlyPublishPath() {
        val staged = stage(plan())
        val logged = log(staged, 0)
        val legacy = logged.copy(file = ActiveWorkoutFile.LegacyJournal,
            document = sdk.parse(logged.document.formatted.replace("status: in-progress\n", "")))
        journal.save(legacy)
        val restored = requireNotNull(journal.load(storage.id))
        val edited = repo.active.checkpoint(restored, editor.rename(restored, "Legacy carry"))
        assertNull(repo.active.flush(edited))
        assertNull(storage.read(edited.path))
        assertTrue(repo.snapshot().history.workouts.isEmpty())
        val finished = repo.prepareFinish(edited, start.plusSeconds(60))
        assertEquals("finished", repo.publish(finished).entry.document.meta("status"))
    }

    @Test fun carryRoundTripsWithoutInventingASplitAndEditsItsDistance() {
        val staged = stage(plan())
        val logged = log(staged, 0)
        val carry = logged.document.exercises.first().sets.single()
        assertEquals(SetBodyView.Cardio::class.java, carry.body.javaClass)
        assertEquals(SetMode.LoadedDistance, carry.mode())
        assertEquals("100 kg × 20m", carry.label(WeightUnit.Kg))
        assertNull(pace("20m", (carry.body as SetBodyView.Cardio).duration))
        val input = SetInput.from(carry, WeightUnit.Kg)
        assertEquals("", input.second)
        val edited = editor.updateLogged(logged, 0, carry, input.copy(distance = "25", second = "20"), WeightUnit.Kg)
        val set = edited.document.exercises[0].sets.single()
        assertEquals("100 kg × 25m × 20s", set.label(WeightUnit.Kg))
    }

    @Test fun unicodeRoutineOverwriteRequiresTheConfirmedRevisionAndPreservesTargets() {
        val title = "推拉腿"
        val path = "programs/推拉腿.md"
        val names = listOf("深蹲")
        assertEquals(RoutineSave.Saved, repo.routines.save(title, names))
        val source = requireNotNull(storage.read(path))
        val targets = "\n## Targets\n- Quads: 75\n- Lower back: 25\n"
        val withTargets = source.utf8() + targets
        storage.replace(path, withTargets.bytes(), source.digest())
        assertEquals(RoutineSave.Saved, repo.routines.save(title, names))
        val conflict = repo.routines.save(title, listOf("弯举")) as RoutineSave.Conflict
        assertEquals(withTargets, storage.read(path)?.utf8())
        val changed = withTargets.replace("75", "90").bytes()
        storage.replace(path, changed, conflict.digest)
        assertThrows(VaultConflict::class.java) { repo.routines.overwrite(conflict) }
        val current = repo.routines.save(title, listOf("弯举")) as RoutineSave.Conflict
        repo.routines.overwrite(current)
        assertEquals("# 推拉腿\n\n## Exercises\n- 弯举\n" + targets.replace("75", "90"), storage.read(path)?.utf8())
        assertEquals(listOf("弯举"), repo.snapshot().routines.single().plan.exercises.map { it.name })
    }

    @Test fun recordsCompareEveryMeasurementIndependentlyAndIgnoreWarmups() {
        val prior = entry("prior", listOf("100kg × 5", "BW × 17", "1:40", "40m", "150m × 0:00 @150kg", "2km × 4:30"))
        val newer = entry("newer", listOf(
            "220.462262lbs × 6", "BW × 18", "1:42", "50m", "50m × 0:00 @152kg",
            "2km × 4:10", "50m × 1s", "300kg × 10 *warmup*", "2km × 1:00 *warmup*",
        ), extra = "\n## Short\n- 50m × 1s\n\n## Untimed\n- 2km × 0:00\n")
        val newRecords = HistoryIndex(listOf(prior)).newRecords(newer).associate { it.performance.kind to it.performance }
        assertEquals(SetPerformance.Kind.entries.toSet(), newRecords.keys)
        assertEquals("100 kg × 6", newRecords[SetPerformance.Kind.Strength]?.display(WeightUnit.Kg))
        assertEquals("BW × 18", newRecords[SetPerformance.Kind.Bodyweight]?.display(WeightUnit.Kg))
        assertEquals("1:42", newRecords[SetPerformance.Kind.Timed]?.display(WeightUnit.Kg))
        assertEquals("50m", newRecords[SetPerformance.Kind.Distance]?.display(WeightUnit.Kg))
        assertEquals("152 kg × 50m", newRecords[SetPerformance.Kind.LoadedDistance]?.display(WeightUnit.Kg))
        assertEquals("2:05/km · 2km in 4:10", newRecords[SetPerformance.Kind.Cardio]?.display(WeightUnit.Kg))
        val records = HistoryIndex(listOf(newer)).records
        assertEquals("Best Distance", records.single { it.exercise == "Short" }.performance.title)
        assertEquals("Longest Distance", records.single { it.exercise == "Untimed" }.performance.title)
    }

    private fun plan(): PlanEntry {
        storage.create("next.md", ("# HYROX\n\nnote: Keep the first round easy\n\n## Exercises\n" +
            "- Sled Push | 2×20m @ 100kg\n- Plank | 3×60s\n- Run | R1: 400m @ race pace\n").bytes())
        return requireNotNull(repo.snapshot().next)
    }

    private fun stage(plan: PlanEntry): ActiveWorkout = repo.start(plan.title, plan.plan.exercises.map {
        PlannedExercise(it.name, Exercise.defaultMode(it.name), it.target)
    }, plan.digest, start, note = plan.plan.note)

    private fun log(workout: ActiveWorkout, index: Int): ActiveWorkout =
        editor.log(workout, index, workout.exercises[index].rows.first().id, WeightUnit.Kg, loggedAt = { start })

    private fun entry(path: String, sets: List<String>, extra: String = ""): WorkoutEntry =
        WorkoutEntry(path, sdk.parse("# 2026-12-01 Hybrid\n\n## Mixed\n" +
            sets.joinToString("\n") { "- $it" } + "\n" + extra), path)
}
