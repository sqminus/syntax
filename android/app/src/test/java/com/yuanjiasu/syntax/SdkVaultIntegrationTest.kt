package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.*
import com.yuanjiasu.syntax.sdk.BoundaryException
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.WorkoutCommand
import com.yuanjiasu.syntax.sdk.HeadingEdit
import com.yuanjiasu.syntax.vault.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth

class SdkVaultIntegrationTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val start = Instant.parse("2026-12-01T10:00:00Z")
    private val end = start.plusSeconds(123)
    private lateinit var vault: FileVaultStorage
    private lateinit var journal: RecoveryJournal
    private lateinit var repo: VaultRepository

    @Before fun setup() {
        assumeTrue("Set SYNTAX_SDK_HOST_LIBS to the host SDK directory", !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank())
        vault = FileVaultStorage(temp.newFolder())
        journal = RecoveryJournal(temp.newFolder(), sdk)
        repo = VaultRepository(vault, sdk, journal)
    }

    @Test fun localizedSelectionReopensWithCanonicalHistoryAndPreviousWeight() {
        val catalog = CatalogFixture.exercises
        val picked = CatalogFixture.chinese.index(catalog).search("平板卧推").first()
        val english = Exercise.search(catalog, "Bench Press").first()
        assertSame(english, picked)
        val workout = repo.start("周一卧推", listOf(PlannedExercise(picked.name, picked.mode)), null, start)
        val row = workout.exercises.single().rows.first().id
        val logged = editor.log(workout.updateInput(0, row) { it.copy(first = "62.5", second = "8") },
            0, row, WeightUnit.Kg, loggedAt = { start })
        val saved = repo.publish(repo.prepareFinish(logged, end)).entry
        val source = requireNotNull(vault.read(saved.path))

        val history = VaultRepository(vault, sdk, journal).snapshot().history
        val reopened = history.exercise(english).single().workout
        assertEquals("周一卧推", reopened.title)
        assertEquals("Bench Press", reopened.document.exercises.single().name)
        assertEquals("Bench Press", history.records.single().exercise)
        assertEquals("62.5 kg × 8", history.previous(english.name, 0).single().label(WeightUnit.Kg))
        assertArrayEquals(source, vault.read(saved.path))
    }

    @Test fun switchingLanguagesAcrossRecoveryPreservesDraftAndPublishesOnce() {
        val journalDir = temp.newFolder()
        val firstRepo = VaultRepository(vault, sdk, RecoveryJournal(journalDir, sdk))
        val catalog = CatalogFixture.exercises
        val chinese = CatalogFixture.chinese
        val picked = chinese.index(catalog).search("平板卧推").first()
        val original = firstRepo.start("周一卧推", listOf(
            PlannedExercise(picked.name, picked.mode, rowCount = 2),
            PlannedExercise("周一卧推", SetMode.Strength, rowCount = 1),
        ), null, start, note = "握距不变，pause 1s")
        val (loggedId, pendingId) = original.exercises.first().rows.map { it.id }
        val ready = original.updateInput(0, loggedId) {
            it.copy(first = "62.5", second = "8", note = "胸前停顿", rpe = 8.5)
        }
        val logged = editor.log(ready, 0, loggedId, WeightUnit.Kg, loggedAt = { start })
        val checkpoint = firstRepo.active.checkpoint(original, logged)
        firstRepo.active.flush(checkpoint)
        val pending = checkpoint.updateInput(0, pendingId) {
            it.copy(first = "65.5", second = "6", note = "下一组", massUnit = WeightUnit.Kg)
        }
        firstRepo.active.checkpoint(checkpoint, pending)
        val before = requireNotNull(vault.read(original.path))
        val journalFile = journalDir.listFiles()!!.single()
        val journalBytes = journalFile.readBytes()

        val restarted = RecoveryJournal(journalDir, sdk)
        val reopened = VaultRepository(vault, sdk, restarted)
        for (language in listOf(CatalogLanguage.English, chinese)) {
            val restored = requireNotNull(restarted.load(vault.id))
            reopened.active.flush(restored)
            assertEquals(original.id, restored.id)
            assertEquals("周一卧推", restored.title)
            assertEquals("握距不变，pause 1s", restored.document.sessionNote)
            assertEquals(listOf("Bench Press", "周一卧推"), restored.document.exercises.map { it.name })
            val label = language.name(picked)
            assertSame(picked, language.index(catalog).search(label).first())
            assertEquals(pending.exercises, restored.exercises)
            assertEquals(start, restored.startedAt)
            assertEquals(WeightUnit.Kg, restored.inputUnit)
            val set = restored.document.exercises.first().sets.single()
            assertEquals("62.5 kg × 8", set.label(WeightUnit.Kg))
            assertEquals("胸前停顿", set.note)
            assertEquals(8.5, set.rpe!!, 0.0)
            assertArrayEquals(before, vault.read(original.path))
            assertArrayEquals(journalBytes, journalFile.readBytes())
            assertTrue(reopened.snapshot().history.workouts.isEmpty())
        }

        val restored = requireNotNull(restarted.load(vault.id))
        val resumed = editor.log(restored, 0, pendingId, WeightUnit.Kg)
        val finalDraft = reopened.active.checkpoint(restored, resumed)
        reopened.active.flush(finalDraft)
        val prepared = reopened.prepareFinish(finalDraft, end)
        reopened.publish(prepared)
        reopened.publish(prepared)
        val saved = reopened.snapshot().history.workouts.single()
        assertEquals(original.path, saved.path)
        assertEquals("握距不变，pause 1s", saved.document.sessionNote)
        val sets = saved.document.exercises.single().sets
        assertEquals(listOf("胸前停顿", "下一组"), sets.map { it.note })
        assertEquals("65.5 kg × 6", sets.last().label(WeightUnit.Kg))
    }

    @Test fun pinnedSdkPreservesIosFixturesByteForByte() {
        for (name in listOf("timed-and-cardio", "streams-and-laps", "units-kg-lbs-bodyweight",
            "rpe-warmup-notes", "legacy-title-prose-date", "custom-and-duplicate-names")) {
            val text = resource("$name.workout.md")
            assertEquals(name, text, sdk.parse(text).formatted)
        }
    }

    @Test fun undatedMultibyteLegacyTitleIsPreservedExactly() {
        val text = "# 胸背训练\r\n\r\n## 划船\r\n- 20kg × 8\r\n"
        val document = sdk.parse(text)
        assertEquals("胸背训练", document.heading!!.title)
        assertEquals("划船", document.exercises.single().name)
        assertEquals(text, document.formatted)
    }

    @Test fun unsupportedBlocksRemainReadableAndRejectEdits() {
        val source = resource("streams-and-laps.workout.md")
        assertEquals(EditabilityView.READ_ONLY, sdk.parse(source).editability)
        assertThrows(BoundaryException.UnsupportedSyntax::class.java) { sdk.apply(source, WorkoutCommand.FinishWorkout) }
    }

    @Test fun readsPlanMetadataAndOptionalTargets() {
        val text = "# Leg day\r\n\r\nnote: pause at the bottom\r\nscheduled: 2026-12-06\r\n\r\n## Exercises\r\n- Squat | 5x5 @ 100kg\r\n- Plank\r\n\r\n## Notes\r\n- Ignore this\r\n"
        val plan = sdk.plan(text)
        assertEquals("Leg day", plan.title)
        assertEquals("pause at the bottom", plan.note)
        assertEquals("2026-12-06", plan.scheduled)
        assertEquals(listOf("Squat", "Plank"), plan.exercises.map { it.name })
        assertEquals(listOf("5x5 @ 100kg", null), plan.exercises.map { it.target })
    }

    @Test fun savesUpNextTargetsAndClearsOnlyTheConfirmedPlan() {
        val original = "# Leg day\n\n## Exercises\n- Squat | 5x5 @ 100kg\n- Plank | 2×60s\n".bytes()
        vault.create("next.md", original)
        val next = requireNotNull(repo.snapshot().next)
        assertEquals(RoutineSave.Saved, repo.routines.savePlan("Leg routine", next.plan.exercises))

        val routine = repo.snapshot().routines.single()
        assertEquals(next.plan.exercises, routine.plan.exercises)
        assertArrayEquals(original, vault.read("next.md"))
        val newer = "# Updated\n\n## Exercises\n- Row\n".bytes()
        vault.replace("next.md", newer, next.digest)
        assertEquals(ArchiveResult.CHANGED, repo.removePlan(next))
        assertArrayEquals(newer, vault.read("next.md"))

        assertEquals(ArchiveResult.ARCHIVED, repo.removePlan(requireNotNull(repo.snapshot().next)))
        assertEquals(ArchiveResult.ARCHIVED, repo.removePlan(routine))
        assertNull(vault.read("next.md"))
        assertNull(vault.read(routine.path))
        assertTrue(repo.snapshot().routines.isEmpty())
    }

    @Test fun emptyAndMalformedPlansCannotOfferAnEmptySession() {
        vault.create("next.md", "# Empty\n## Exercises\n- | 3x5\n".bytes())
        assertNull(repo.snapshot().next)
    }

    @Test fun startsFinishesAndArchivesTheExactUpNextSource() {
        val plan = "# Tempo\r\n## Exercises\r\n- Bench Press | 3x8\r\n- Plank\r\n".bytes()
        vault.create("next.md", plan)
        val next = repo.snapshot().next!!
        val workout = repo.start(next.title, listOf(PlannedExercise("Bench Press", SetMode.Strength, "3x8"),
            PlannedExercise("Plank", SetMode.Timed)), next.digest, start)
        assertEquals(3, workout.exercises.first().rows.size)
        assertEquals(1, workout.exercises.last().rows.size)
        assertArrayEquals(plan, vault.read("next.md"))
        val logged = lift(workout)
        val prepared = repo.prepareFinish(logged, end)
        assertEquals(logged.document.exercises.first().sets, prepared.document.exercises.single().sets)
        val first = repo.publish(prepared)
        val retry = repo.publish(prepared)
        assertEquals(first.entry.hash, retry.entry.hash)
        assertNull(vault.read("next.md"))
        assertArrayEquals(plan, vault.read(".syntax-next-${workout.id}.md"))
        assertEquals("finished", first.entry.document.meta("status"))
        assertEquals(123.0, first.entry.duration!!, 0.0)
        assertEquals(listOf("Bench Press"), first.entry.document.exercises.map { it.name })
        assertNull(repo.snapshot().next)
    }

    @Test fun finishPreservesAnUpNextPlanChangedByAnotherApp() {
        val original = "# Old\n## Exercises\n- Bench Press\n".bytes()
        vault.create("next.md", original)
        val workout = repo.start("Old", listOf(PlannedExercise("Bench Press", SetMode.Strength)), original.digest(), start)
        val newPlan = "# New\n## Exercises\n- Row\n".bytes()
        assertEquals(ArchiveResult.ARCHIVED, vault.archive("next.md", ".replace.md", original.digest()))
        vault.create("next.md", newPlan)
        val result = repo.publish(repo.prepareFinish(lift(workout), end))
        assertEquals(ArchiveResult.CHANGED, result.nextArchive)
        assertArrayEquals(newPlan, vault.read("next.md"))
        assertEquals("New", repo.snapshot().next!!.title)
    }

    @Test fun finishNeverOverwritesAWorkoutAtItsDestination() {
        val plan = "# Push\n## Exercises\n- Bench Press\n".bytes()
        vault.create("next.md", plan)
        val workout = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), plan.digest(), start)
        val prepared = repo.prepareFinish(lift(workout), end)
        vault.create(prepared.path, "external content".bytes())
        assertThrows(VaultConflict::class.java) { repo.publish(prepared) }
        assertEquals("external content", vault.read(prepared.path)!!.utf8())
        assertArrayEquals(plan, vault.read("next.md"))
        assertEquals(end, journal.load(vault.id)!!.finishAt)
    }

    @Test fun keepPlanSurvivesRecoveringAnInterruptedFinish() {
        val plan = "# Push\n## Exercises\n- Bench Press\n".bytes()
        vault.create("next.md", plan)
        val workout = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), plan.digest(), start)
        val prepared = repo.prepareFinish(lift(workout), end)
        assertNotNull(prepared.nextDigest)
        repo.prepareFinish(prepared, end, keepPlan = true)

        val restored = requireNotNull(journal.load(vault.id))
        assertNull(restored.nextDigest)
        assertNull(repo.publish(restored).nextArchive)
        assertArrayEquals(plan, vault.read("next.md"))
    }

    @Test fun routineWritesMatchIosAndAreIdempotent() {
        vault.create("programs/sample-push.md", resource("sample-push.md").bytes())
        assertTrue(repo.snapshot().routines.single().plan.exercises.isNotEmpty())
        val names = listOf("Bench Press", "Plank")
        val path = "programs/push-core.md"
        assertEquals(RoutineSave.Saved, repo.routines.save("  Push / Core  ", names))
        assertEquals(RoutineSave.Saved, repo.routines.save("Push / Core", names))
        assertEquals("# Push / Core\n\n## Exercises\n- Bench Press\n- Plank\n", vault.read(path)!!.utf8())
        assertTrue(repo.routines.save("Push / Core", listOf("Squat")) is RoutineSave.Conflict)
    }

    @Test fun preservesUnrelatedBytesAcrossHeadingEdits() {
        val source = "# 2026-12-01 Workout\r\n\r\n## 1. Row\r\n- 20kg × 8\r\n\r\n---\r\n*syntax*\r\n"
        val renamed = sdk.heading(source, HeadingEdit.RenameExercise(0u, "Cable Row"))
        assertEquals(source.replace("1. Row", "1. Cable Row"), renamed.formatted)
        val appended = sdk.heading(renamed.formatted, HeadingEdit.AppendExercises(listOf("Plank", "深蹲")))
        assertEquals(listOf("Cable Row", "Plank", "深蹲"), appended.exercises.map { it.name })
        assertTrue(appended.formatted.endsWith("\r\n---\r\n*syntax*\r\n"))
        assertEquals("# 2026-12-01 推日", sdk.heading(appended.formatted, HeadingEdit.RenameWorkout("推日"))
            .formatted.substringBefore("\r\n"))
    }

    @Test fun editsSavedWorkoutInPlaceWithoutChangingItsOtherLinesOrTheActiveDraft() {
        val path = "workouts/2026-12-01_saved.workout.md"
        val source = "# 2026-12-01 Upper body\n\nstatus: finished\n\n## Bench Press\n" +
            "- 135lbs × 5 @RPE8 \"last set\"\n\n## Row\n- 50kg × 8\n"
        vault.create(path, source.bytes())
        repo.start("Live workout", emptyList(), null, start)
        val entry = repo.snapshot().history.workouts.single()
        val renamed = repo.editWorkout(entry) { text, sdk -> sdk.heading(text, HeadingEdit.RenameWorkout("Push")) }
        val set = renamed.document.exercises.first().sets.single()
        val edited = repo.editWorkout(renamed) { text, sdk ->
            val input = SetInput.from(set, WeightUnit.Kg).copy(second = "6")
            sdk.apply(text, WorkoutCommand.EditSet(0u, set.index, input.editedSpec(set, WeightUnit.Kg)))
        }

        val expected = source.replace("Upper body", "Push").replace("135lbs × 5", "135lbs × 6")
        assertEquals(expected, vault.read(path)?.utf8())
        assertEquals(edited, repo.snapshot().history.workouts.single())
        assertEquals(listOf(path), vault.list("workouts"))
        assertNull(journal.load(vault.id))
    }

    @Test fun refusesToOverwriteAWorkoutChangedSinceItWasOpened() {
        val path = "workouts/2026-12-01_saved.workout.md"
        val source = "# 2026-12-01 Original\n\n## Row\n- 50kg × 8\n".bytes()
        val updated = "# 2026-12-01 External edit\n\n## Row\n- 52.5kg × 8\n".bytes()
        vault.create(path, source)
        val stale = repo.snapshot().history.workouts.single()
        vault.replace(path, updated, source.digest())

        assertThrows(VaultConflict::class.java) {
            repo.editWorkout(stale) { text, sdk -> sdk.heading(text, HeadingEdit.RenameWorkout("Stale")) }
        }
        assertArrayEquals(updated, vault.read(path))
    }

    @Test fun activeWorkoutLogsAndEditsStrengthBodyweightTimedAndCardio() {
        val workout = startLift()
        val withExercises = editor.append(workout, listOf(PlannedExercise("Push-up", SetMode.Bodyweight),
            PlannedExercise("Plank", SetMode.Timed), PlannedExercise("Rowing", SetMode.Cardio)))
        val withSets = listOf("135" to "5", "" to "12", "" to "45", "500m" to "1:55")
            .foldIndexed(withExercises) { i, current, (first, second) ->
                val id = current.exercises[i].rows.first().id
                editor.log(current.updateInput(i, id) { it.copy(first = first, second = second) }, i, id, WeightUnit.Lb)
            }
        val records = withSets.document.exercises.map { it.sets.single() }
        assertEquals(listOf(SetMode.Strength, SetMode.Bodyweight, SetMode.Timed, SetMode.Cardio), records.map { it.mode() })
        assertEquals("135 lb × 5", records[0].label(WeightUnit.Lb))
        assertEquals("BW × 12", records[1].label(WeightUnit.Kg))
        assertTrue(records.last().body is SetBodyView.Cardio)
        val warmup = editor.setWarmup(withSets, 0, records[0])
        assertTrue(warmup.document.exercises[0].sets[0].warmup)
        assertEquals(3, editor.remove(warmup, 0).document.exercises.size)
    }

    @Test fun crashRecoveryRestoresTypedDraftsLoggedSetsAndStartTime() {
        val initial = startLift()
        val first = initial.exercises.single().rows.first().id
        val logged = editor.log(initial.updateInput(0, first) { it.copy(first = "90", second = "6") },
            0, first, WeightUnit.Kg, loggedAt = { start })
        val pendingId = logged.exercises.single().rows.first().id
        val pending = logged.updateInput(0, pendingId) { it.copy(first = "92.5", second = "", warmup = true) }
        journal.save(pending)
        val restored = journal.load(vault.id)!!
        assertEquals(start, restored.startedAt)
        assertEquals(pending.exercises, restored.exercises)
        assertEquals("90 kg × 6", restored.document.exercises[0].sets[0].label(WeightUnit.Kg))
        assertNull(journal.load("some-other-vault"))
        journal.clear(vault.id)
        assertNull(journal.load(vault.id))
    }

    @Test fun firstSuccessfullyLoggedWarmupStartsThePersistedClock() {
        val prepared = startLift()
        val rowId = prepared.exercises.single().rows.first().id
        val firstLog = start.plusSeconds(45)
        assertEquals(0L, prepared.elapsedSeconds(firstLog))
        assertSame(prepared, editor.log(prepared, 0, "absent", WeightUnit.Kg,
            loggedAt = { error("There is no set to save") }))
        assertThrows(IllegalArgumentException::class.java) {
            editor.log(prepared, 0, rowId, WeightUnit.Kg)
        }
        assertNull(journal.load(vault.id))

        val ready = prepared.updateInput(0, rowId) { it.copy(first = "50", second = "7", warmup = true) }
        val logged = editor.log(ready, 0, rowId, WeightUnit.Kg, loggedAt = { firstLog })
        journal.save(logged)
        val restored = requireNotNull(journal.load(vault.id))
        assertEquals(firstLog, restored.startedAt)
        assertEquals(8L, restored.elapsedSeconds(firstLog.plusSeconds(8)))
        assertEquals(firstLog, lift(restored).startedAt)
        val finished = repo.prepareFinish(restored, end)
        assertEquals(78.0, repo.publish(finished).entry.duration!!, 0.0)
    }

    @Test fun legacyDraftStartIsUsedOnlyWhenItHasLoggedSets() {
        val prepared = startLift()
        journal.save(prepared.copy(file = ActiveWorkoutFile.LegacyJournal))
        val file = temp.root.walkTopDown().single { it.isFile && it.extension == "json" }
        fun makeLegacy() {
            val data = JSONObject(file.readText())
            data.remove("firstLog")
            data.put("started", start.toString())
            file.writeText(data.toString())
        }

        makeLegacy()
        assertNull(requireNotNull(journal.load(vault.id)).startedAt)
        journal.save(lift(prepared))
        makeLegacy()
        assertEquals(start, requireNotNull(journal.load(vault.id)).startedAt)
    }

    @Test fun arrangingDuplicateExercisesKeepsEachLogAndDraftWithItsOwnIdentity() {
        val name = PlannedExercise("Bench Press", SetMode.Strength)
        val prepared = repo.start("Push", listOf(name, name), null, start)
        val first = lift(prepared)
        val (firstId, secondId) = first.exercises.map { it.id }
        val draftId = first.exercises[1].rows.first().id
        val edited = first.updateInput(1, draftId) { it.copy(first = "90", second = "6") }
        val layout = edited.layout.copy(order = listOf(secondId, firstId))
            .toggleCollapsed(firstId).focus(secondId)
            .configureGroup(emptyList(), listOf(firstId, secondId), advance = true)
        journal.save(edited.copy(layout = layout))

        val restored = requireNotNull(journal.load(vault.id))
        assertEquals(listOf(secondId, firstId), restored.orderedExerciseIds)
        assertEquals(layout, restored.layout)
        assertEquals("50 kg × 7", restored.document.exercises[0].sets.single().label(WeightUnit.Kg))
        assertEquals("90", restored.exercises[1].rows.first().first)
        val second = editor.log(restored, 1, draftId, WeightUnit.Kg)
        assertEquals("90 kg × 6", second.document.exercises[1].sets.single().label(WeightUnit.Kg))
    }

    @Test fun journalRemembersTheUnitOfUncommittedWeights() {
        val session = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, start, WeightUnit.Lb)
        val id = session.exercises.single().rows.first().id
        journal.save(session.updateInput(0, id) { it.copy(first = "100") })
        val restored = journal.load(vault.id)!!
        assertEquals(WeightUnit.Lb, restored.inputUnit)
        assertEquals("45.36", restored.convertInputs(WeightUnit.Kg).exercises.single().rows.first().first)
    }

    @Test fun historyBucketsAndPrsUseDatesAndMixedUnits() {
        fun store(name: String, title: String, sets: String) = vault.create("workouts/$name.workout.md",
            "# $title\n\n## Bench Press\n$sets\n".bytes())
        store("2026-11-28_100000", "2026-11-28 Push", "- 100kg × 3")
        store("2026-12-01_100000", "2026-12-01 Push", "- 230lbs × 2\n- 500kg × 1 *warmup*")
        val history = repo.snapshot().history
        assertEquals(listOf(1, 1), history.weekly(LocalDate.parse("2026-12-01"), 2).map { it.sessions })
        assertEquals(listOf(1, 1), history.monthly(LocalDate.parse("2026-12-01"), 2).map { it.sessions })
        assertEquals(1, history.calendar(YearMonth.parse("2026-12"))[LocalDate.parse("2026-12-01")]?.size)
        assertEquals(104.3262451, (history.records.single().performance as SetPerformance.Strength).kg, 1e-7)
        assertEquals(1, history.previous(" bench  PRESS ", 0).size)
        val latest = history.workouts.first()
        assertEquals(208.6524902, latest.stats.volumeKg, 1e-7)
        assertEquals(2L, latest.stats.reps)
        assertEquals(1, HistoryIndex(history.workouts.drop(1)).newRecords(latest).size)
        assertTrue(history.newRecords(latest).isEmpty())
        assertTrue(HistoryIndex(emptyList()).newRecords(latest).isEmpty())
    }

    @Test fun previousSetsMatchDuplicateOccurrenceAndSkipWarmups() {
        vault.create("workouts/2026-11-29.workout.md", (
            "# 2026-11-29 Row\n\n## Row\n- 10kg × 4\n\n## Row\n- 20kg × 8\n"
        ).bytes())
        vault.create("workouts/2026-11-30.workout.md", (
            "# 2026-11-30 Row\n\n## Row\n- 30kg × 6\n\n## Row\n- 1kg × 5 *warmup*\n"
        ).bytes())
        val history = repo.snapshot().history
        assertEquals("30 kg × 6", history.previous("row", 0).single().label(WeightUnit.Kg))
        assertEquals("20 kg × 8", history.previous("row", 1).single().label(WeightUnit.Kg))
        assertTrue(history.previous("row", 2).isEmpty())
    }

    @Test fun repeatedSetsUseLatestWorkingValuesAndPreserveAnExplicitClear() {
        var workout = startLift()
        val ids = workout.exercises.single().rows.map { it.id }
        workout = workout.updateInput(0, ids[0]) { it.copy(first = "100", second = "5") }
        workout = editor.log(workout, 0, ids[0], WeightUnit.Kg)
        workout = workout.updateInput(0, ids[1]) { it.copy(first = "150", second = "1", warmup = true) }
        workout = editor.log(workout, 0, ids[1], WeightUnit.Kg)
        workout = workout.updateInput(0, ids[3]) { it.copy(first = "", firstEntered = true) }
        journal.save(workout)
        workout = journal.load(workout.vaultId)!!
        assertThrows(IllegalArgumentException::class.java) {
            editor.log(workout, 0, ids[3], WeightUnit.Kg)
        }
        workout = editor.log(workout, 0, ids[2], WeightUnit.Kg)
        assertEquals("100 kg × 5", workout.document.exercises.single().sets.last().label(WeightUnit.Kg))
        workout = workout.updateInput(0, ids[3]) { it.copy(first = "95", firstEntered = true) }
        workout = editor.log(workout, 0, ids[3], WeightUnit.Kg)
        assertEquals("95 kg × 5", workout.document.exercises.single().sets.last().label(WeightUnit.Kg))
    }

    @Test fun historyFillsOnlyTheMissingPartOfAPlanAndConvertsWeight() {
        vault.create("workouts/2026-11-30.workout.md",
            "# 2026-11-30 Push\n\n## Bench Press\n- 0:45\n- 220.46lbs × 5\n".bytes())
        val workout = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength, "4x8")), null, start)
        val past = repo.snapshot().history.previous(workout, 0)
        val row = workout.exercises.single().rows.first()
        val logged = editor.log(workout, 0, row.id, WeightUnit.Kg, past)
        assertEquals("100 kg × 8", logged.document.exercises.single().sets.single().label(WeightUnit.Kg))
    }

    @Test fun calendarRetainsAllWorkoutsOnTheSameDate() {
        listOf("Push", "Pull").forEach { title ->
            vault.create("workouts/2026-12-01-$title.workout.md", "# 2026-12-01 $title\n".bytes())
        }
        val history = repo.snapshot().history
        val days = history.calendar(YearMonth.parse("2026-12"))
        assertEquals(1, days.size)
        assertEquals(2, days.values.single().size)
        assertEquals(setOf("Push", "Pull"), days.values.single().map { it.title }.toSet())
    }

    @Test fun legacyDatesAreStrictAndActiveFilesStayOutOfHistory() {
        listOf(
            "legacy" to "# 19 Feb 2026 Push",
            "invalid" to "# 31 Feb 2026 Impossible",
            "2026-02-20_active" to "# 2026-02-20 Active\nstatus: in-progress",
        ).forEach { (name, text) ->
            vault.create("workouts/$name.workout.md", "$text\n\n## Bench Press\n- 100kg × 5\n".bytes())
        }
        val history = repo.snapshot().history
        assertEquals(listOf("19 Feb 2026 Push", "31 Feb 2026 Impossible"), history.workouts.map { it.title })
        assertEquals(LocalDate.parse("2026-02-19"), history.workouts.first().date)
        assertNull(history.workouts.last().date)
    }

    @Test fun recordsBreakSameWeightTiesByWorkingReps() {
        fun entry(name: String, reps: Int) = WorkoutEntry(name, sdk.parse(
            "# 2026-12-01 Push\n\n## Bench Press\n- 170kg × 20 *warmup*\n- 100kg × $reps\n"), name)
        val history = HistoryIndex(listOf(entry("baseline", 5)))
        assertTrue(history.newRecords(entry("equal", 5)).isEmpty())
        assertEquals(6u, (history.newRecords(entry("improved", 6)).single().performance as SetPerformance.Strength).reps)
    }

    private fun startLift() = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, start)
    private fun lift(workout: ActiveWorkout): ActiveWorkout {
        val first = workout.exercises[0].rows[0].id
        return editor.log(workout.updateInput(0, first) { it.copy(first = "50", second = "7") },
            0, first, WeightUnit.Kg, loggedAt = { start })
    }
}
