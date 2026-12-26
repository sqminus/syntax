package com.yuanjiasu.syntax.vault

import com.yuanjiasu.syntax.integrations.CalendarPlan
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.ActiveWorkoutEditor
import com.yuanjiasu.syntax.domain.ActiveWorkoutFile
import com.yuanjiasu.syntax.domain.workoutNoteMarkdown
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.HistoryIndex
import com.yuanjiasu.syntax.domain.PlannedExercise
import com.yuanjiasu.syntax.domain.VaultDay
import com.yuanjiasu.syntax.domain.VaultPlanning
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.WorkoutSdk
import com.yuanjiasu.syntax.domain.meta
import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.WorkoutCommand
import com.yuanjiasu.syntax.sdk.PlanView
import com.yuanjiasu.syntax.sdk.ScheduleEntryRecord
import java.io.IOException
import java.util.concurrent.CancellationException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.UUID
import java.util.logging.Level
import java.util.logging.Logger

private val scheduleLogger = Logger.getLogger("VaultRepository")

enum class ScheduleSource { Vault, Calendar }

data class PlanEntry(
    val title: String, val plan: PlanView, val path: String, val digest: String,
    /** Set for a `schedule.md` day: the date to mark completed, and its linked goal. */
    val scheduleDate: String? = null,
    val goalTitle: String? = null,
)
data class VaultSnapshot(
    val history: HistoryIndex = HistoryIndex(emptyList()),
    val next: PlanEntry? = null,
    val routines: List<PlanEntry> = emptyList(),
    val custom: List<Exercise> = emptyList(),
    val skipped: List<String> = emptyList(),
    val customRevision: String? = null,
    val planning: VaultPlanning = VaultPlanning(),
    /** Planned `schedule.md` sessions by date, routines resolved. */
    val sessions: Map<LocalDate, PlanEntry> = emptyMap(),
    /** The next planned `schedule.md` day, shown as Up Next only when `next.md` is absent. */
    val scheduled: PlanEntry? = null,
) {
    val upNext get() = next ?: scheduled
}

data class PublishedWorkout(val entry: WorkoutEntry, val nextArchive: ArchiveResult?, val scheduleUpdateFailure: Exception? = null)

class VaultRepository(val storage: VaultStorage, private val sdk: WorkoutSdk, private val journal: RecoveryJournal) {
    private val editor = ActiveWorkoutEditor(sdk)
    internal val active = ActiveWorkoutStore(storage, journal)
    internal val routines = RoutineStore(storage, sdk)
    internal val customExercises = CustomExerciseStore(storage)

    private data class CachedWorkout(val version: VaultFileVersion, val workout: WorkoutEntry?)
    private var workoutCache = mutableMapOf<String, CachedWorkout>()

    @Synchronized
    fun snapshot(today: LocalDate = LocalDate.now()): VaultSnapshot {
        val skipped = mutableListOf<String>()
        fun <T> read(path: String, decode: (ByteArray) -> T?): T? = attempt(path, skipped) {
            storage.read(path)?.let(decode)
        }
        val workouts = readWorkouts(skipped)
        val routines = storage.snapshotEntries("programs")
            .filter { it.path.endsWith(".md") && !it.path.substringAfterLast('/').startsWith('.') }
            .mapNotNull { file ->
                attempt(file.path, skipped) {
                    file.read()?.let { bytes ->
                        parsePlan(file.path, file.path.substringAfterLast('/').removeSuffix(".md"), bytes)
                    }
                }
            }
        val customFile = read(CustomExerciseStore.path) { it }
        val custom = attempt(CustomExerciseStore.path, skipped) {
            customFile?.takeIf { it.isNotEmpty() }?.let { Exercise.custom(it.utf8()) }
        }.orEmpty()
        val next = read("next.md") { parsePlan("next.md", "Up Next", it) }
        val schedule = read(VaultPlanning.SCHEDULE) { it.utf8() }.orEmpty()
        val goals = read(VaultPlanning.GOALS) { it.utf8() }.orEmpty()
        val planning = if (schedule.isBlank() && goals.isBlank()) {
            VaultPlanning()
        } else {
            attempt(VaultPlanning.SCHEDULE, skipped) {
                VaultPlanning.parse(schedule, goals, sdk)
            } ?: VaultPlanning()
        }
        val sessions = planning.days.mapNotNull { (day, plan) ->
            plan.planned.firstOrNull()?.let { day to session(it, planning, routines) }
        }.toMap()
        val scheduled = if (next != null || schedule.isBlank()) null else attempt(VaultPlanning.SCHEDULE, skipped) {
            sdk.nextPlanned(schedule, today.toString())?.let { session(it, planning, routines) }
                ?.takeIf { it.plan.exercises.isNotEmpty() }
        }
        return VaultSnapshot(HistoryIndex(workouts), next, routines, custom, skipped, customFile?.digest(),
            planning, sessions, scheduled)
    }

    /** Uses the entry's own exercises, or the `routine:` program when it lists none. */
    private fun session(entry: ScheduleEntryRecord, planning: VaultPlanning, routines: List<PlanEntry>): PlanEntry {
        val routine = entry.routine?.removeSuffix(".md")?.let { slug ->
            routines.firstOrNull { it.path == "programs/$slug.md" }
        }
        val exercises = entry.exercises.ifEmpty { routine?.plan?.exercises.orEmpty() }
        val plan = PlanView(entry.title, entry.note, entry.date, exercises)
        return PlanEntry(entry.title.ifBlank { "Up Next" }, plan, VaultPlanning.SCHEDULE, runCatching { revision(entry) }.getOrDefault(""),
            scheduleDate = entry.date, goalTitle = planning.goal(entry.goal)?.title ?: entry.goal)
    }

    private fun revision(entry: ScheduleEntryRecord) = sdk.writeSchedule(listOf(entry)).bytes().digest()

    private fun checkedSchedule(sourceType: ScheduleSource = ScheduleSource.Calendar): List<ScheduleEntryRecord> {
        val source = requireNotNull(storage.read(VaultPlanning.SCHEDULE)).utf8()
        val view = sdk.schedule(source)
        require(view.errors.isEmpty() && (sourceType == ScheduleSource.Vault || view.warnings.isEmpty()))
        require(view.entries.isNotEmpty() || source.trim() == "# Schedule")
        require(view.entries.distinctBy { it.date }.size == view.entries.size)
        return view.entries
    }

    @Synchronized
    internal fun calendarPlans(): List<CalendarPlan> {
        val entries = checkedSchedule()
        val plans = entries.map { entry ->
            val slug = entry.routine?.removeSuffix(".md")
            val routine = if (slug != null && !slug.startsWith(".") && '/' !in slug && entry.exercises.isEmpty()) {
                val path = "programs/$slug.md"
                storage.read(path)?.let { parsePlan(path, slug, it) }
            } else null
            CalendarPlan(entry, session(entry, VaultPlanning(), listOfNotNull(routine)))
        }
        check(entries == checkedSchedule())
        return plans
    }

    /** Sets the planned `schedule.md` entry on [date] to completed, if the file still has one. */
    @Synchronized
    fun markScheduled(date: String, expected: String? = null): Boolean {
        val current = storage.read(VaultPlanning.SCHEDULE) ?: return false
        val entry = sdk.schedule(current.utf8()).entries.singleOrNull { it.date == date } ?: return false
        if (expected != null && revision(entry) != expected) return false
        val updated = VaultPlanning.markCompleted(current.utf8(), date, sdk) ?: return false
        storage.replace(VaultPlanning.SCHEDULE, updated.bytes(), current.digest())
        return true
    }

    private fun parsePlan(path: String, fallback: String, bytes: ByteArray): PlanEntry? {
        val parsed = sdk.plan(bytes.utf8())
        if (parsed.exercises.isEmpty()) return null
        return PlanEntry(parsed.title ?: fallback, parsed, path, bytes.digest())
    }

    private fun readWorkouts(skipped: MutableList<String>): List<WorkoutEntry> {
        val nextCache = mutableMapOf<String, CachedWorkout>()
        val workouts = storage.snapshotEntries("workouts").mapNotNull { file ->
            if (!file.path.endsWith(".workout.md") || file.path.substringAfterLast('/').startsWith('.')) {
                return@mapNotNull null
            }
            attempt(file.path, skipped) {
                val version = file.version
                val cached = workoutCache[file.path]
                if (cached != null && cached.version == version) {
                    nextCache[file.path] = cached
                    cached.workout
                } else {
                    val bytes = file.read() ?: throw IOException("Workout disappeared during refresh")
                    val workout = parseWorkout(file.path, bytes)
                    if (version != null) nextCache[file.path] = CachedWorkout(version, workout)
                    workout
                }
            }
        }
        workoutCache = nextCache
        return workouts.sortedWith(compareByDescending<WorkoutEntry> { it.date }.thenByDescending { it.path })
    }

    private fun parseWorkout(path: String, bytes: ByteArray): WorkoutEntry? {
        val document = sdk.parse(bytes.utf8())
        if (document.meta("status")?.equals("in-progress", true) == true ||
            (document.heading == null && document.exercises.isEmpty())) return null
        return WorkoutEntry(path, document, bytes.digest())
    }

    private inline fun <T> attempt(path: String, skipped: MutableList<String>, block: () -> T?): T? =
        try {
            block()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            skipped += path
            null
        }

    fun start(
        title: String, planned: List<PlannedExercise>, nextDigest: String?, now: Instant,
        inputUnit: WeightUnit = WeightUnit.Kg, note: String? = null, scheduleDate: String? = null,
        scheduleRevision: String? = null, scheduleSource: ScheduleSource = ScheduleSource.Vault,
    ): ActiveWorkout {
        check(journal.loadDraft(storage.id) == null) { "Resume or discard the workout already in progress." }
        val time = now.atZone(ZoneId.systemDefault())
        val date = time.toLocalDate()
        val id = UUID.randomUUID().toString()
        val day = VaultDay.format(date)
        val path = "workouts/${day}_${time.format(clockTime)}_${id.take(8)}.workout.md"
        val source = "status: in-progress\n" + workoutNoteMarkdown(note)
        val document = sdk.apply(source, WorkoutCommand.StartWorkout(title, day))
        val initial = ActiveWorkout(id, storage.id, null, date, path, document,
            nextDigest = nextDigest, scheduleDate = scheduleDate, inputUnit = inputUnit,
            scheduleRevision = scheduleDate?.let { day ->
                val current = checkedSchedule(scheduleSource).single { it.date == day }
                check(current.status == com.yuanjiasu.syntax.sdk.ScheduleStatusView.PLANNED)
                revision(current).also { check(scheduleRevision == null || it == scheduleRevision) }
            })
        return if (planned.isEmpty()) initial else editor.append(initial, planned)
    }

    fun prepareFinish(workout: ActiveWorkout, end: Instant, keepPlan: Boolean = false): ActiveWorkout {
        require(workout.vaultId == storage.id)
        val prepared = if (workout.finishAt != null) workout else {
            val expected = active.flush(workout)
            editor.finish(workout, end).copy(file = ActiveWorkoutFile.Checkpoint(expected))
        }
        val pending = if (keepPlan && prepared.nextDigest != null) prepared.copy(nextDigest = null) else prepared
        if (pending !== workout) journal.save(pending)
        return pending
    }

    @Synchronized
    fun publish(prepared: ActiveWorkout): PublishedWorkout {
        require(prepared.vaultId == storage.id && prepared.finishAt != null)
        val bytes = prepared.document.formatted.bytes()
        val expected = (prepared.file as? ActiveWorkoutFile.Checkpoint)?.expectedDigest
        storage.writeRevision(prepared.path, bytes, expected)
        workoutCache.remove(prepared.path)
        val archive = prepared.nextDigest?.let {
            storage.archive("next.md", ".syntax-next-${prepared.id}.md", it)
        }
        var scheduleFailure: Exception? = null
        prepared.scheduleDate?.let { date ->
            try {
                prepared.scheduleRevision?.let { markScheduled(date, it) }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                scheduleFailure = error
                scheduleLogger.log(Level.WARNING, "Could not mark schedule $date completed", error)
            }
        }
        return PublishedWorkout(WorkoutEntry(prepared.path, prepared.document, bytes.digest()), archive, scheduleFailure)
    }

    @Synchronized
    fun editWorkout(entry: WorkoutEntry, edit: (String, WorkoutSdk) -> DocumentView): WorkoutEntry {
        require(entry.document.editability == EditabilityView.EDITABLE) { "This workout is read-only." }
        val current = storage.read(entry.path) ?: throw VaultConflict(entry.path)
        if (current.digest() != entry.hash) throw VaultConflict(entry.path)
        val document = edit(current.utf8(), sdk)
        val bytes = document.formatted.bytes()
        if (bytes.contentEquals(current)) return entry
        storage.replace(entry.path, bytes, entry.hash)
        workoutCache.remove(entry.path)
        return WorkoutEntry(entry.path, document, bytes.digest())
    }

    @Synchronized
    fun archiveWorkout(entry: WorkoutEntry): ArchiveResult {
        val backup = "workouts/.trash-${UUID.randomUUID()}.md"
        return storage.archive(entry.path, backup, entry.hash).also {
            if (it != ArchiveResult.CHANGED) workoutCache.remove(entry.path)
        }
    }

    fun removePlan(entry: PlanEntry): ArchiveResult {
        val path = entry.path
        require(path == "next.md" || (path.startsWith("programs/") && path.endsWith(".md")))
        val folder = path.substringBeforeLast('/', "")
        val backup = ".trash-${UUID.randomUUID()}.md"
        return storage.archive(path, if (folder.isEmpty()) backup else "$folder/$backup", entry.digest)
    }

    private companion object {
        val clockTime: DateTimeFormatter = DateTimeFormatter.ofPattern("HHmmss")
    }
}
