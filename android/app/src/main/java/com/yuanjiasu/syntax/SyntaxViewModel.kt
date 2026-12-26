package com.yuanjiasu.syntax

import android.app.Application
import com.yuanjiasu.syntax.integrations.CalendarState
import com.yuanjiasu.syntax.integrations.CalendarSync
import android.net.Uri
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.yuanjiasu.syntax.domain.ActiveExerciseLayout
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.ActiveWorkoutEditor
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.CatalogLanguage
import com.yuanjiasu.syntax.domain.CustomExerciseDraft
import com.yuanjiasu.syntax.domain.HistoryIndex
import com.yuanjiasu.syntax.domain.PersonalRecord
import com.yuanjiasu.syntax.domain.PlannedExercise
import com.yuanjiasu.syntax.domain.RustWorkoutSdk
import com.yuanjiasu.syntax.domain.SavedWorkoutEdit
import com.yuanjiasu.syntax.domain.SetAnnotation
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.SetTimerState
import com.yuanjiasu.syntax.domain.TimedSet
import com.yuanjiasu.syntax.domain.durationSeconds
import com.yuanjiasu.syntax.domain.normalizeDuration
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.convertInputs
import com.yuanjiasu.syntax.domain.toggleDistanceUnit
import com.yuanjiasu.syntax.domain.exerciseKey
import com.yuanjiasu.syntax.domain.mode
import com.yuanjiasu.syntax.domain.loggedDistanceUnit
import com.yuanjiasu.syntax.domain.update
import com.yuanjiasu.syntax.domain.updateInput
import com.yuanjiasu.syntax.integrations.HealthConnect
import com.yuanjiasu.syntax.integrations.RestTimerService
import com.yuanjiasu.syntax.sdk.BoundaryException
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.WorkoutCommand
import com.yuanjiasu.syntax.sdk.HeadingEdit
import com.yuanjiasu.syntax.vault.ArchiveResult
import com.yuanjiasu.syntax.vault.FileVaultStorage
import com.yuanjiasu.syntax.vault.CoachProfile
import com.yuanjiasu.syntax.vault.PlanEntry
import com.yuanjiasu.syntax.vault.RecoveryJournal
import com.yuanjiasu.syntax.vault.RoutineSave
import com.yuanjiasu.syntax.vault.SafVaultStorage
import com.yuanjiasu.syntax.vault.ScheduleSource
import com.yuanjiasu.syntax.vault.VaultConflict
import com.yuanjiasu.syntax.vault.VaultRepository
import com.yuanjiasu.syntax.vault.VaultSnapshot
import com.yuanjiasu.syntax.vault.VaultZipExporter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant

data class FinishedWorkout(val entry: WorkoutEntry, val records: List<PersonalRecord>)
data class VaultUi(val snapshot: VaultSnapshot = VaultSnapshot(), val error: String? = null)

/**
 * Debounces keystroke draft writes onto [ioDispatcher] under [journalMutex], decoupled from
 * the command-commit mutex (`queue`). A monotonic [draftGeneration] prevents any delayed
 * draft write from overwriting a newer structural write or lifecycle flush.
 */
internal class DraftPersistenceCoordinator(
    private val scope: CoroutineScope,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val debounceMs: Long = 300L,
    private val persist: (ActiveWorkout) -> Unit,
) {
    val journalMutex = Mutex()
    private var draftGeneration = 0L
    private var draftSaveJob: Job? = null
    private var dirtyDraft = false
    private var pendingWorkout: ActiveWorkout? = null

    fun schedule(snapshot: ActiveWorkout) {
        draftSaveJob?.cancel()
        val generation = ++draftGeneration
        dirtyDraft = true
        pendingWorkout = snapshot
        draftSaveJob = scope.launch {
            delay(debounceMs)
            writeIfCurrent(snapshot, generation)
        }
    }

    suspend fun <T> withStructuralWrite(block: suspend () -> T): T {
        draftSaveJob?.cancel()
        draftSaveJob = null
        draftGeneration++
        dirtyDraft = false
        pendingWorkout = null
        return journalMutex.withLock { block() }
    }

    fun flushSync() {
        draftSaveJob?.cancel()
        draftSaveJob = null
        val pending = if (dirtyDraft) pendingWorkout else null
        val generation = ++draftGeneration
        dirtyDraft = false
        pendingWorkout = null
        if (pending != null) {
            runBlocking(ioDispatcher) {
                journalMutex.withLock {
                    if (generation == draftGeneration) {
                        persist(pending)
                    }
                }
            }
        }
    }

    private suspend fun writeIfCurrent(snapshot: ActiveWorkout, generation: Long) {
        withContext(ioDispatcher) {
            journalMutex.withLock {
                if (generation != draftGeneration) return@withLock
                persist(snapshot)
                if (generation == draftGeneration) {
                    dirtyDraft = false
                    pendingWorkout = null
                }
            }
        }
    }
}

class SyntaxViewModel(private val app: Application) : AndroidViewModel(app) {
    private val preferences = AppPreferences(app)
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val journal = RecoveryJournal(File(app.filesDir, "recovery"), sdk,
        stagedDirectory = File(app.noBackupFilesDir, "staged-workouts"))
    private val queue = Mutex()
    private val draftPersistence = DraftPersistenceCoordinator(viewModelScope, persist = journal::remember)
    private val calendars = CalendarSync(app)
    internal var calendarState by mutableStateOf(CalendarState())
        private set

    internal fun publishCalendar(choice: Long? = null) = run(indicate = false) {
        calendarState = io { calendars.refresh(repository, choice) }
    }

    internal fun openCalendar(url: String) = run {
        if (workout != null || summary != null || setTimer != null) return@run
        val plan = io { calendars.resolve(repository, url) } ?: return@run
        startPlan(plan, ScheduleSource.Calendar)
    }

    private val healthConnect = HealthConnect(app)
    private var repository = repository(preferences.load().vault)
    internal var simplifiedChinese by mutableStateOf(CatalogLanguage.English)
        private set
    private var catalog: List<Exercise> by mutableStateOf(emptyList())
    private var pendingCount = 0

    var settings by mutableStateOf(preferences.load())
        private set
    var vault by mutableStateOf(VaultUi())
        private set
    var workout by mutableStateOf<ActiveWorkout?>(null)
        private set
    var summary by mutableStateOf<FinishedWorkout?>(null)
        private set
    var activeVisible by mutableStateOf(false)
        private set
    var ready by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    var refreshing by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
        private set

    val exercises: List<Exercise> by derivedStateOf {
        val logged = vault.snapshot.history.workouts.flatMap { entry ->
            entry.document.exercises.map { row ->
                Exercise(row.name, row.sets.firstNotNullOfOrNull(SetRecord::mode) ?: SetMode.Strength)
            }
        }
        val defined = catalog + vault.snapshot.custom
        val aliases = defined.flatMap { it.aliases }.map(String::exerciseKey).toSet()
        (defined + logged.filterNot { it.name.exerciseKey() in aliases }).distinctBy { it.name.exerciseKey() }.sortedBy { it.name.exerciseKey() }
    }

    private var timer by mutableStateOf<SetTimerState?>(null)
    internal val setTimer get() = timer?.takeIf { it.set.exerciseIndex(workout) != null }

    internal fun startSetTimer(index: Int, row: SetInput) {
        val current = workout ?: return
        if (busy || setTimer != null || current.finishAt != null) return
        val exercise = current.exercises.getOrNull(index) ?: return
        val target = durationSeconds(normalizeDuration(row.second))?.toLong()?.takeIf { it in 1..UInt.MAX_VALUE.toLong() }
        val set = TimedSet(current.id, exercise.id, row.id, current.document.exercises[index].name, target)
        if (set.exerciseIndex(current) == null) return
        RestTimerService.cancel(app)
        timer = SetTimerState.start(set, System.currentTimeMillis())
    }

    internal fun advanceSetTimer() {
        timer = setTimer?.at(System.currentTimeMillis())
    }

    internal fun skipSetCountdown() {
        timer = setTimer?.skip(System.currentTimeMillis())
    }

    internal fun toggleSetPause() {
        timer = setTimer?.togglePause(System.currentTimeMillis())
    }

    internal fun cancelSetTimer() { timer = null }

    internal fun logSetTimer(onLogged: () -> Unit) {
        if (busy) return
        val state = setTimer ?: return
        val now = System.currentTimeMillis()
        val result = state.stopAndLog(now) ?: return
        val frozen = if (state is SetTimerState.Paused) state else state.togglePause(now)
        timer = frozen
        run {
            val current = workout ?: return@run
            val index = result.set.exerciseIndex(current) ?: return@run
            val input = current.updateInput(index, result.set.rowId, result::applyTo)
            if (persistSet(input, index, result.set.rowId)) {
                timer = null
                onLogged()
            }
        }
    }

    val vaultLabel get() = repository.storage.label
    internal val vaultId get() = repository.storage.id
    val healthStatus get() = healthConnect.status

    val themeSettings get() = settings.copy(palette = DEFAULT_PALETTE)

    init {
        RestTimerService.restore(app)
        run {
            val (builtIns, language) = io {
                fun read(file: String) = app.assets.open("catalog/$file").use { it.readBytes() }
                val bytes = read("exercise-catalog.json")
                Exercise.catalog(bytes.decodeToString()) to CatalogLanguage.load("zh-Hans", bytes, ::read)
            }
            simplifiedChinese = language
            catalog = builtIns
            reload()
            recover(open = true)
        }
    }

    fun exercise(name: String): Exercise {
        val key = name.exerciseKey()
        return (catalog + vault.snapshot.custom).firstOrNull { it.name.exerciseKey() == key }
            ?: (catalog + vault.snapshot.custom).firstOrNull { exercise -> exercise.aliases.any { it.exerciseKey() == key } }
            ?: exercises.firstOrNull { it.name.exerciseKey() == key }
            ?: Exercise(name, Exercise.defaultMode(name), custom = true)
    }

    fun onError(value: String) { message = value }
    fun consumeMessage() { message = null }
    fun closeSummary() { summary = null }
    fun minimize() { activeVisible = false }
    fun closeActive() {
        if (busy) return
        if (workout?.canFinish == false && setTimer == null) discard() else minimize()
    }
    fun resume() { if (workout != null) activeVisible = true }



    fun refresh() {
        refreshHealthPermission()
        if (!ready || refreshing) return
        refreshing = true
        run { try { reload() } finally { refreshing = false } }
    }

    internal fun refreshHealthPermission() {
        if (!settings.health) return
        run(indicate = false) {
            if (!settings.health) return@run
            try {
                if (!io { healthConnect.hasWritePermission() }) storeSettings(settings.copy(health = false))
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                message = app.getString(R.string.error_health_check)
            }
        }
    }

    internal fun setHealthSync(enabled: Boolean) = run(indicate = false) {
        storeSettings(settings.copy(health = enabled))
    }

    fun settings(change: (AppSettings) -> AppSettings) {
        val next = change(settings)
        if (next.unit == settings.unit) storeSettings(next)
        else run {
            val effective = change(settings)
            workout?.takeIf { it.finishAt == null }?.let { save(it.convertInputs(effective.unit)) }
            storeSettings(change(settings))
        }
    }

    fun switchVault(uri: Uri?) = run {
        if (uri == settings.vault) return@run
        flushDraft()
        val target = io { repository(uri) }
        val snapshot = io { target.snapshot() }
        val restored = draftPersistence.withStructuralWrite { loadDraft(target.storage.id) }
        RestTimerService.cancel(app)
        timer = null
        repository = target
        storeSettings(settings.copy(vault = uri))
        vault = VaultUi(snapshot)
        publishCalendar()
        workout = restored
        activeVisible = false
        summary = null
        resumePersistence(restored)
    }

    internal fun saveCustomExercise(
        draft: CustomExerciseDraft, previousName: String?, revision: String?, sourceVault: String,
        failed: (String) -> Unit, saved: (String) -> Unit,
    ) = run {
        val name = try {
            check(sourceVault == vaultId) { "The vault changed. Reopen the editor." }
            val key = draft.name.exerciseKey()
            require(catalog.none { entry ->
                (listOf(entry.name) + entry.aliases).any { it.exerciseKey() == key }
            }) { "An exercise with that name already exists." }
            io { repository.customExercises.save(draft, previousName, revision) }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: VaultConflict) {
            reload()
            failed("exercises.json changed. Cancel and reopen the editor.")
            return@run
        } catch (error: Exception) {
            failed(errorMessage(error))
            return@run
        }
        reload()
        saved(name)
        message = app.getString(R.string.exercise_saved)
    }

    internal fun deleteCustomExercise(
        name: String, revision: String?, sourceVault: String, deleted: () -> Unit,
    ) = run {
        check(sourceVault == vaultId) { "The vault changed. Reopen the exercise." }
        io { repository.customExercises.delete(name, revision) }
        reload()
        deleted()
        message = app.getString(R.string.exercise_deleted)
    }

    internal fun loadCoach(loaded: (CoachProfile) -> Unit) = run {
        loaded(io { CoachProfile.load(repository.storage) })
    }

    internal fun saveCoach(text: String, revision: String?, sourceVault: String, saved: () -> Unit) = run {
        check(sourceVault == vaultId) { "The vault changed. Reload the coach profile." }
        try {
            io { CoachProfile.save(repository.storage, text, revision) }
            saved()
            message = app.getString(R.string.settings_coach_saved)
        } catch (_: VaultConflict) {
            message = app.getString(R.string.settings_coach_changed)
        }
    }

    fun startEmpty() = begin("Workout", emptyList(), null)

    fun start(plan: PlanEntry) = run { startPlan(plan) }

    private suspend fun startPlan(plan: PlanEntry, source: ScheduleSource = ScheduleSource.Vault) {
        val upNext = plan.path == "next.md"
        val planned = plan.plan.exercises.map {
            val picked = exercise(it.name)
            PlannedExercise(it.name, picked.mode, it.target, canonicalName = picked.name)
        }
        val scheduled = plan.scheduleDate != null
        startWorkout(plan.title, planned, plan.digest.takeIf { upNext }, plan.plan.note.takeIf { upNext || scheduled },
            plan.scheduleDate, plan.digest.takeIf { scheduled }, source)
    }

    fun repeat(entry: WorkoutEntry) = begin(entry.title, entry.document.exercises.map { record ->
        val picked = exercise(record.name)
        PlannedExercise(record.name, record.sets.firstNotNullOfOrNull(SetRecord::mode) ?: picked.mode,
            rowCount = record.sets.size, canonicalName = picked.name,
            distanceUnit = record.sets.firstNotNullOfOrNull(SetRecord::loggedDistanceUnit))
    }, null)

    fun append(picked: List<Exercise>) = mutate { current ->
        editor.append(current, picked.map { PlannedExercise(it.name, it.mode) })
    }

    fun toggleDistance(index: Int) = mutate { it.toggleDistanceUnit(index) }

    fun replace(index: Int, picked: Exercise) = mutate { editor.replace(it, index, PlannedExercise(picked.name, picked.mode)) }
    fun rename(title: String) = mutate { editor.rename(it, title) }
    fun remove(index: Int) = mutate { editor.remove(it, index) }
    fun mode(index: Int, mode: SetMode) = mutate {
        it.update(index) { draft ->
            if (draft.mode == mode) draft else draft.copy(mode = mode, rows = draft.rows.map { row ->
                row.copy(first = "", second = "", distance = "", firstEntered = false, secondEntered = false,
                    massUnit = null, distanceUnit = null)
            })
        }
    }

    fun changeInput(index: Int, id: String, change: (SetInput) -> SetInput) {
        val current = workout ?: return
        if (busy || current.finishAt != null) return
        val updated = current.updateInput(index, id, change)
        workout = updated
        draftPersistence.schedule(updated)
    }

    fun flushDraft() {
        draftPersistence.flushSync()
    }

    override fun onCleared() {
        flushDraft()
        super.onCleared()
    }

    fun addSet(index: Int) = mutate { it.update(index) { draft -> draft.copy(rows = draft.rows + SetInput()) } }
    fun deleteDraft(index: Int, id: String) = mutate {
        it.update(index) { draft -> draft.copy(rows = draft.rows.filterNot { row -> row.id == id }) }
    }

    fun arrangeExercises(ids: List<String>, saved: (List<String>) -> Unit) = run {
        val current = workout ?: return@run
        if (current.finishAt != null) return@run
        val previous = current.orderedExerciseIds
        val next = current.layout.copy(order = ids).orderedIds(previous)
        if (next != previous) save(current.copy(layout = current.layout.copy(order = next)))
        saved(previous)
    }

    fun focusExercise(id: String) = updateExerciseLayout { it.focus(id) }
    fun toggleExerciseCollapsed(id: String) = updateExerciseLayout { it.toggleCollapsed(id) }

    fun configureSuperset(previous: List<String>, members: List<String>, advance: Boolean) =
        updateExerciseLayout { it.configureGroup(previous, members, advance) }

    private fun updateExerciseLayout(edit: (ActiveExerciseLayout) -> ActiveExerciseLayout) = mutate { current ->
        current.copy(layout = edit(current.layout).reconcile(current.exercises.map { it.id }))
    }

    fun log(index: Int, id: String, onLogged: () -> Unit) = run {
        val current = workout ?: return@run
        if (current.finishAt != null || setTimer != null) return@run
        if (persistSet(current, index, id)) onLogged()
    }

    private suspend fun persistSet(current: ActiveWorkout, index: Int, id: String): Boolean {
        val previous = vault.snapshot.history.previous(current, index)
        val logged = io { editor.log(current, index, id, settings.unit, previous) }
        if (logged === current) return false
        val exercise = current.exercises[index]
        val warmup = exercise.rows.first { it.id == id }.warmup
        val pending = logged.exercises.filter { draft -> draft.rows.any { !it.warmup } }.map { it.id }.toSet()
        val progress = logged.layout.recordSet(exercise.id, warmup, pending)
        save(logged.copy(layout = progress.layout))
        if (progress.rest) RestTimerService.start(app, settings.rest) else RestTimerService.cancel(app)
        return true
    }

    fun editLogged(index: Int, set: SetRecord, input: SetInput, saved: () -> Unit = {}) = run {
        val current = workout ?: return@run
        if (current.finishAt == null) save(io { editor.updateLogged(current, index, set, input, settings.unit) })
        saved()
    }
    fun warmupLogged(index: Int, set: SetRecord) = mutate { editor.setWarmup(it, index, set) }
    fun deleteLogged(index: Int, set: SetRecord) = mutate { editor.deleteLogged(it, index, set.index) }
    fun annotateLogged(index: Int, set: SetRecord, annotation: SetAnnotation, saved: () -> Unit) = run {
        val current = workout ?: return@run
        if (current.finishAt == null) save(io { editor.annotateLogged(current, index, set, annotation) })
        saved()
    }
    fun sessionNote(note: String?, saved: () -> Unit) = run {
        val current = workout ?: return@run
        if (current.finishAt == null) save(io { editor.sessionNote(current, note) })
        saved()
    }

    fun discard() = run {
        val current = workout ?: return@run
        if (current.finishAt != null) return@run
        draftPersistence.withStructuralWrite { io { repository.active.discard(current) } }
        RestTimerService.cancel(app)
        timer = null
        workout = null
        activeVisible = false
    }

    fun finish(keepPlan: Boolean = false) = run {
        val current = workout ?: return@run
        val prepared = draftPersistence.withStructuralWrite {
            io { repository.prepareFinish(current, Instant.now(), keepPlan) }
        }
        workout = prepared
        timer = null
        RestTimerService.cancel(app)
        complete(prepared)
    }

    internal fun saveRoutine(
        name: String, entry: WorkoutEntry, conflict: (RoutineSave.Conflict) -> Unit, saved: () -> Unit,
    ) = run {
        handleRoutineSave(io { repository.routines.save(name, entry.document.exercises.map { it.name }) }, conflict, saved)
    }

    internal fun saveRoutine(
        name: String, entry: PlanEntry, conflict: (RoutineSave.Conflict) -> Unit, saved: () -> Unit,
    ) = run {
        handleRoutineSave(io { repository.routines.savePlan(name, entry.plan.exercises) }, conflict, saved)
    }

    private suspend fun handleRoutineSave(result: RoutineSave, conflict: (RoutineSave.Conflict) -> Unit, saved: () -> Unit) {
        when (result) {
            RoutineSave.Saved -> routineSaved(saved)
            is RoutineSave.Conflict -> conflict(result)
        }
    }

    internal fun removePlan(entry: PlanEntry) = run {
        val outcome = io { repository.removePlan(entry) }
        reload()
        message = when {
            outcome == ArchiveResult.CHANGED -> "The plan changed in the vault. Review it and try again."
            entry.path == "next.md" -> "Up Next cleared"
            else -> "Routine deleted"
        }
    }

    internal fun overwriteRoutine(conflict: RoutineSave.Conflict, saved: () -> Unit) = run {
        io { repository.routines.overwrite(conflict) }
        routineSaved(saved)
    }

    private suspend fun routineSaved(saved: () -> Unit) {
        saved()
        message = app.getString(R.string.ui_routine_saved)
        reload()
    }

    fun editSaved(entry: WorkoutEntry, change: () -> SavedWorkoutEdit, failed: (String) -> Unit, saved: () -> Unit) = run {
        try {
            val edit = change()
            io { repository.editWorkout(entry, edit::apply) }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (conflict: VaultConflict) {
            reload()
            throw conflict
        } catch (error: Exception) {
            failed(errorMessage(error))
            return@run
        }
        reload()
        saved()
    }

    fun archive(entry: WorkoutEntry, archived: () -> Unit) = run {
        val outcome = io { repository.archiveWorkout(entry) }
        check(outcome == ArchiveResult.ARCHIVED) { "This workout changed. Refresh and try again." }
        archived()
        reload()
    }

    fun exportVault(share: (File) -> Unit) = run {
        val tree = settings.vault
        val zip = io {
            val entries = if (tree == null) VaultZipExporter.fileEntries(internalVault)
            else VaultZipExporter.documentEntries(app, tree)
            VaultZipExporter.export(entries, app.cacheDir)
        }
        share(zip)
    }

    fun diagnose(result: (String) -> Unit) = run {
        val info = io {
            val started = sdk.apply("", WorkoutCommand.StartWorkout("Diagnostics", "2026-12-01"))
            val doc = sdk.heading(started.formatted, HeadingEdit.AppendExercises(listOf("Bench Press")))
            check(doc.exercises.single().name == "Bench Press")
            check(sdk.plan("# Example\n## Exercises\n- Plank | 30s\n").exercises.single().target == "30s")
            app.getString(R.string.settings_sdk_passed)
        }
        result(info)
    }

    private fun begin(
        title: String, planned: List<PlannedExercise>, next: String?, note: String? = null, scheduleDate: String? = null,
    ) = run { startWorkout(title, planned, next, note, scheduleDate, null) }

    private suspend fun startWorkout(title: String, planned: List<PlannedExercise>, next: String?,
        note: String?, scheduleDate: String?, revision: String?,
        source: ScheduleSource = ScheduleSource.Vault) {
        if (workout != null) {
            activeVisible = true
            return
        }
        workout = draftPersistence.withStructuralWrite {
            io {
                repository.start(title, planned, next, Instant.now(), settings.unit, note, scheduleDate, revision, source)
                    .also(journal::remember)
            }
        }
        activeVisible = true
    }

    private fun mutate(indicate: Boolean = true, edit: (ActiveWorkout) -> ActiveWorkout) = run(indicate) {
        val current = workout ?: return@run
        if (current.finishAt == null) save(io { edit(current) })
    }

    private suspend fun save(current: ActiveWorkout) {
        val previous = workout ?: return
        val pending = draftPersistence.withStructuralWrite {
            io { repository.active.checkpoint(previous, current) }
        }
        workout = pending
        timer = setTimer
        io { repository.active.flush(pending) }
    }

    private suspend fun resumePersistence(restored: ActiveWorkout?) {
        if (restored == null) return
        if (restored.finishAt != null) complete(restored)
        else io { repository.active.flush(restored) }
    }

    private suspend fun recover(open: Boolean) {
        val restored = loadDraft(repository.storage.id)
        if (restored == null || restored.finishAt != null) RestTimerService.cancel(app)
        workout = restored
        activeVisible = open && restored != null
        resumePersistence(restored)
    }

    private suspend fun loadDraft(vaultId: String): ActiveWorkout? = io {
        val restored = journal.loadDraft(vaultId) ?: return@io null
        if (restored.finishAt != null || restored.inputUnit == settings.unit) restored
        else restored.convertInputs(settings.unit).also(journal::remember)
    }

    private suspend fun complete(prepared: ActiveWorkout) {
        val published = io { repository.publish(prepared) }
        val history = HistoryIndex(vault.snapshot.history.workouts.filterNot { it.path == published.entry.path })
        val records = history.newRecords(published.entry)
        if (settings.health) {
            try {
                io { healthConnect.write(prepared) }
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                message = app.getString(R.string.error_sync)
            }
        }
        draftPersistence.withStructuralWrite { io { journal.clear(prepared.vaultId) } }
        workout = null
        activeVisible = false
        summary = FinishedWorkout(published.entry, records)
        if (published.nextArchive == ArchiveResult.CHANGED) {
            message = app.getString(R.string.error_plan_changed)
        } else if (published.scheduleUpdateFailure != null) {
            message = errorMessage(published.scheduleUpdateFailure)
        }
        reload()
    }

    private suspend fun reload() {
        vault = try {
            VaultUi(io { repository.snapshot() }).also { publishCalendar() }
        } catch (error: Exception) {
            if (error is CancellationException) throw error
            vault.copy(error = errorMessage(error))
        }
    }

    private fun storeSettings(next: AppSettings) {
        preferences.save(next)
        settings = next
    }

    private val internalVault get() = File(app.filesDir, "SyntaxVault")

    private fun repository(uri: Uri?) = VaultRepository(
        if (uri == null) FileVaultStorage(internalVault) else SafVaultStorage(app, uri),
        sdk, journal,
    )

    private fun run(indicate: Boolean = true, operation: suspend () -> Unit) {
        if (indicate) {
            pendingCount++
            busy = true
        }
        viewModelScope.launch {
            try {
                queue.withLock { operation() }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                message = errorMessage(error)
            } catch (_: LinkageError) {
                message = app.getString(R.string.error_sdk)
            } finally {
                if (indicate) busy = --pendingCount > 0
                ready = true
            }
        }
    }

    private suspend fun <T> io(work: suspend () -> T): T = withContext(Dispatchers.IO) { work() }

    private fun errorMessage(error: Exception): String = app.getString(when (error) {
        is BoundaryException.Validation -> R.string.error_validation
        is BoundaryException.UnsupportedSyntax -> R.string.error_unsupported
        is VaultConflict -> R.string.error_vault_conflict
        is SecurityException -> R.string.error_access
        else -> R.string.error_action
    })
}
