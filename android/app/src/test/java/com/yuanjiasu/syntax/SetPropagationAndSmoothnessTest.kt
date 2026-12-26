package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.*
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.RecoveryJournal
import com.yuanjiasu.syntax.vault.VaultRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.time.Instant
import java.util.concurrent.atomic.AtomicInteger

class SetPropagationAndSmoothnessTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val now = Instant.parse("2026-12-01T10:00:00Z")

    private lateinit var logs: File
    private lateinit var drafts: File
    private lateinit var vault: FileVaultStorage

    @Before fun setup() {
        logs = temp.newFolder()
        drafts = temp.newFolder()
        vault = FileVaultStorage(temp.newFolder())
    }

    private fun requireNativeSdk() {
        assumeTrue(
            "Set SYNTAX_SDK_HOST_LIBS to the host SDK directory",
            !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank(),
        )
    }

    private fun loadSet(index: UInt = 0u, weight: Double = 60.0, unit: SetUnitView = SetUnitView.KG, reps: UInt = 10u, warmup: Boolean = false) =
        SetRecord(index, "", warmup, null, null, SetBodyView.Load(weight, unit, true, reps))

    private fun prescribedDraft(weight: String = "60", reps: String = "10", count: Int = 3): ExerciseDraft =
        ExerciseDraft(
            mode = SetMode.Strength,
            rows = List(count) { SetInput(first = weight, second = reps, firstEntered = false, secondEntered = false) },
            target = if (weight.isNotEmpty()) "${count}x$reps @ ${weight}kg" else "${count}x$reps",
        )

    // Case 1: Prescribed live edit propagates (3x10 @ 60kg: edit Set 1 weight to 70 -> Sets 2 & 3 = 70kg x 10)
    @Test fun case1PrescribedLiveEditPropagates() {
        val base = prescribedDraft(weight = "60", reps = "10", count = 3)
        val edited = base.copy(
            rows = base.rows.mapIndexed { idx, row ->
                if (idx == 0) row.copy(first = "70", firstEntered = true) else row
            },
        )
        val row0 = edited.resolveRow(0, emptyList(), emptyList(), WeightUnit.Kg)
        val row1 = edited.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg)
        val row2 = edited.resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg)
        assertEquals("70", row0.first)
        assertEquals("10", row0.second)
        assertEquals("70", row1.first)
        assertEquals("10", row1.second)
        assertEquals("70", row2.first)
        assertEquals("10", row2.second)
    }

    // Case 2: Logged set overrides prescription with zero jump on log
    @Test fun case2LoggedSetOverridesPrescriptionZeroJump() {
        requireNativeSdk()
        val journal = RecoveryJournal(logs, sdk, drafts)
        val repo = VaultRepository(vault, sdk, journal)
        val workout = repo.start(
            "Push",
            listOf(PlannedExercise("Bench Press", SetMode.Strength, target = "3x10 @ 60kg")),
            null,
            now,
            WeightUnit.Kg,
        )
        val row0Id = workout.exercises[0].rows[0].id
        val edited = workout.updateInput(0, row0Id) {
            it.copy(first = "70", second = "8", firstEntered = true, secondEntered = true)
        }
        val beforeSet2 = edited.exercises[0].resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg)
        val beforeSet3 = edited.exercises[0].resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg)
        assertEquals("70", beforeSet2.first)
        assertEquals("8", beforeSet2.second)
        assertEquals("70", beforeSet3.first)
        assertEquals("8", beforeSet3.second)

        val logged = editor.log(edited, 0, row0Id, WeightUnit.Kg, loggedAt = { now })
        val loggedSets = logged.document.exercises[0].sets
        assertEquals(1, loggedSets.size)

        val afterSet2 = logged.exercises[0].resolveRow(0, loggedSets, emptyList(), WeightUnit.Kg)
        val afterSet3 = logged.exercises[0].resolveRow(1, loggedSets, emptyList(), WeightUnit.Kg)
        assertEquals("70", afterSet2.first)
        assertEquals("8", afterSet2.second)
        assertEquals("70", afterSet3.first)
        assertEquals("8", afterSet3.second)
    }

    // Case 3: Reps-only prescription + history (3x10, previous 80kg x 8)
    @Test fun case3RepsOnlyPrescriptionWithHistory() {
        val draft = prescribedDraft(weight = "", reps = "10", count = 3)
        val history = listOf(loadSet(weight = 80.0, reps = 8u))

        val before0 = draft.resolveRow(0, emptyList(), history, WeightUnit.Kg)
        val before1 = draft.resolveRow(1, emptyList(), history, WeightUnit.Kg)
        assertEquals("80", before0.first)
        assertEquals("10", before0.second)
        assertEquals("80", before1.first)
        assertEquals("10", before1.second)

        val loggedSets = listOf(loadSet(weight = 85.0, reps = 12u))
        val remaining = draft.copy(rows = draft.rows.drop(1))
        val afterSet2 = remaining.resolveRow(0, loggedSets, history, WeightUnit.Kg)
        val afterSet3 = remaining.resolveRow(1, loggedSets, history, WeightUnit.Kg)
        assertEquals("85", afterSet2.first)
        assertEquals("12", afterSet2.second)
        assertEquals("85", afterSet3.first)
        assertEquals("12", afterSet3.second)
    }

    // Case 4: Explicit upcoming edit pinned per-field before and after logging Set 1
    @Test fun case4ExplicitUpcomingEditPinnedPerField() {
        val base = prescribedDraft(weight = "60", reps = "10", count = 3)
        val edited = base.copy(
            rows = listOf(
                base.rows[0].copy(first = "70", second = "8", firstEntered = true, secondEntered = true),
                base.rows[1],
                base.rows[2].copy(first = "50", firstEntered = true),
            ),
        )
        val set2Before = edited.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg)
        val set3Before = edited.resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg)
        assertEquals("70", set2Before.first)
        assertEquals("8", set2Before.second)
        assertEquals("50", set3Before.first)
        assertEquals("8", set3Before.second)

        val loggedSets = listOf(loadSet(weight = 70.0, reps = 8u))
        val afterLog = edited.copy(rows = edited.rows.drop(1))
        val set2After = afterLog.resolveRow(0, loggedSets, emptyList(), WeightUnit.Kg)
        val set3After = afterLog.resolveRow(1, loggedSets, emptyList(), WeightUnit.Kg)
        assertEquals("70", set2After.first)
        assertEquals("8", set2After.second)
        assertEquals("50", set3After.first)
        assertEquals("8", set3After.second)
    }

    // Case 5: Warmup isolation (warmup Set 1 never propagates; working Set 1 never overwrites warmup Set 3)
    @Test fun case5WarmupIsolation() {
        val base = prescribedDraft(weight = "60", reps = "10", count = 3)
        val warmupFirst = base.copy(
            rows = listOf(
                base.rows[0].copy(first = "40", second = "5", warmup = true, firstEntered = true, secondEntered = true),
                base.rows[1],
                base.rows[2],
            ),
        )
        val set2 = warmupFirst.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg)
        assertEquals("60", set2.first)
        assertEquals("10", set2.second)

        val warmupThird = base.copy(
            rows = listOf(
                base.rows[0].copy(first = "75", second = "8", firstEntered = true, secondEntered = true),
                base.rows[1],
                base.rows[2].copy(first = "30", second = "6", warmup = true, firstEntered = true, secondEntered = true),
            ),
        )
        val resolvedSet2 = warmupThird.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg)
        val resolvedSet3 = warmupThird.resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg)
        assertEquals("75", resolvedSet2.first)
        assertEquals("8", resolvedSet2.second)
        assertTrue(resolvedSet3.warmup)
        assertEquals("30", resolvedSet3.first)
        assertEquals("6", resolvedSet3.second)
    }

    // Case 6: Per-row massUnit propagation and pinning on Android
    @Test fun case6MassUnitPropagationAndPinning() {
        val base = prescribedDraft(weight = "60", reps = "10", count = 3)
        val edited = base.copy(
            rows = listOf(
                base.rows[0].copy(first = "135", firstEntered = true, massUnit = WeightUnit.Lb),
                base.rows[1],
                base.rows[2].copy(first = "50", firstEntered = true, massUnit = WeightUnit.Kg),
            ),
        )
        val row1 = edited.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg)
        val row2 = edited.resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg)
        assertEquals(WeightUnit.Lb, row1.massUnit)
        assertEquals("135", row1.first)
        assertEquals(WeightUnit.Kg, row2.massUnit)
        assertEquals("50", row2.first)
    }

    // Case 7: Clear active field to "" keeps active row "" without blanking upcoming sets; retyping propagates
    @Test fun case7EmptyFieldNonClobber() {
        val base = prescribedDraft(weight = "60", reps = "10", count = 3)
        val cleared = base.copy(
            rows = listOf(
                base.rows[0].copy(first = "", firstEntered = true),
                base.rows[1],
                base.rows[2],
            ),
        )
        assertEquals("", cleared.resolveRow(0, emptyList(), emptyList(), WeightUnit.Kg).first)
        assertEquals("60", cleared.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg).first)
        assertEquals("60", cleared.resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg).first)

        val retyped = cleared.copy(
            rows = listOf(
                cleared.rows[0].copy(first = "72.5", firstEntered = true),
                cleared.rows[1],
                cleared.rows[2],
            ),
        )
        assertEquals("72.5", retyped.resolveRow(1, emptyList(), emptyList(), WeightUnit.Kg).first)
        assertEquals("72.5", retyped.resolveRow(2, emptyList(), emptyList(), WeightUnit.Kg).first)
    }

    // Case 9: Burst coalescing (20 rapid draft edits within 100ms -> <= 1 disk write after debounce, final value persisted)
    @Test fun case9BurstCoalescingWritesAtMostOnce() = runBlocking {
        requireNativeSdk()
        val journal = RecoveryJournal(logs, sdk, drafts)
        val repo = VaultRepository(vault, sdk, journal)
        var workout = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, now, WeightUnit.Kg)
        val rowId = workout.exercises[0].rows[0].id

        val writes = AtomicInteger(0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val coordinator = DraftPersistenceCoordinator(scope, Dispatchers.IO, debounceMs = 150L) {
                writes.incrementAndGet()
                journal.remember(it)
            }
            for (step in 1..20) {
                workout = workout.updateInput(0, rowId) {
                    it.copy(first = "${50 + step}", second = "8", firstEntered = true, secondEntered = true)
                }
                coordinator.schedule(workout)
                delay(3)
            }
            delay(300)
            assertTrue("Expected <= 1 write, got ${writes.get()}", writes.get() <= 1)
            val restored = requireNotNull(journal.loadDraft(vault.id))
            assertEquals("70", restored.exercises[0].rows[0].first)
        } finally {
            scope.cancel()
        }
    }

    // Case 10: No stale overwrite race (draft edit to 70, immediate log at 75 before debounce -> logged 75 wins)
    @Test fun case10NoStaleOverwriteRace() = runBlocking {
        requireNativeSdk()
        val journal = RecoveryJournal(logs, sdk, drafts)
        val repo = VaultRepository(vault, sdk, journal)
        val initial = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, now, WeightUnit.Kg)
        val rowId = initial.exercises[0].rows[0].id

        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val coordinator = DraftPersistenceCoordinator(scope, Dispatchers.IO, debounceMs = 120L, persist = journal::remember)
            val draft70 = initial.updateInput(0, rowId) {
                it.copy(first = "70", second = "8", firstEntered = true, secondEntered = true)
            }
            coordinator.schedule(draft70)

            val ready75 = draft70.updateInput(0, rowId) {
                it.copy(first = "75", second = "8", firstEntered = true, secondEntered = true)
            }
            val logged = editor.log(ready75, 0, rowId, WeightUnit.Kg, loggedAt = { now })
            coordinator.withStructuralWrite {
                repo.active.checkpoint(ready75, logged)
            }

            delay(250)
            val restored = requireNotNull(journal.loadDraft(vault.id))
            assertFalse(restored.isStaged)
            assertEquals(1, restored.document.exercises[0].sets.size)
            assertEquals("75 kg × 8", restored.document.exercises[0].sets[0].label(WeightUnit.Kg))
        } finally {
            scope.cancel()
        }
    }

    // Case 11: Background/terminate flush persists immediately before debounce
    @Test fun case11BackgroundFlushPersistsImmediately() {
        requireNativeSdk()
        val journal = RecoveryJournal(logs, sdk, drafts)
        val repo = VaultRepository(vault, sdk, journal)
        val initial = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, now, WeightUnit.Kg)
        val rowId = initial.exercises[0].rows[0].id

        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val coordinator = DraftPersistenceCoordinator(scope, Dispatchers.IO, debounceMs = 5_000L, persist = journal::remember)
            val edited = initial.updateInput(0, rowId) {
                it.copy(first = "82.5", second = "5", firstEntered = true, secondEntered = true)
            }
            coordinator.schedule(edited)
            coordinator.flushSync()

            val restored = requireNotNull(journal.loadDraft(vault.id))
            assertEquals("82.5", restored.exercises[0].rows[0].first)
            assertEquals("5", restored.exercises[0].rows[0].second)
        } finally {
            scope.cancel()
        }
    }

    // Case 14: Android non-blocking log (burst of 20 draft schedules + immediate log does not contend on queue and persists cleanly)
    @Test fun case14BurstDraftEditsDoNotBlockLog() = runBlocking {
        requireNativeSdk()
        val journal = RecoveryJournal(logs, sdk, drafts)
        val repo = VaultRepository(vault, sdk, journal)
        var workout = repo.start("Push", listOf(PlannedExercise("Bench Press", SetMode.Strength)), null, now, WeightUnit.Kg)
        val rowId = workout.exercises[0].rows[0].id
        val queue = Mutex()
        val draftWrites = AtomicInteger(0)

        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val coordinator = DraftPersistenceCoordinator(scope, Dispatchers.IO, debounceMs = 200L) {
                draftWrites.incrementAndGet()
                journal.remember(it)
            }
            for (step in 1..20) {
                workout = workout.updateInput(0, rowId) {
                    it.copy(first = "${60 + step}", second = "8", firstEntered = true, secondEntered = true)
                }
                coordinator.schedule(workout)
            }
            // Immediate log acquires queue without waiting on 20 sequential disk writes
            val logged = queue.withLock {
                val next = editor.log(workout, 0, rowId, WeightUnit.Kg, loggedAt = { now })
                coordinator.withStructuralWrite { repo.active.checkpoint(workout, next) }
            }
            delay(250)

            assertEquals(0, draftWrites.get())
            val restored = requireNotNull(journal.loadDraft(vault.id))
            assertEquals(1, restored.document.exercises[0].sets.size)
            assertEquals("80 kg × 8", restored.document.exercises[0].sets[0].label(WeightUnit.Kg))
            assertEquals(logged.id, restored.id)
        } finally {
            scope.cancel()
        }
    }
}
