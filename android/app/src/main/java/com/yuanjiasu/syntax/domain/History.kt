package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.ResolverStyle
import java.time.temporal.TemporalAdjusters.previousOrSame
import java.util.Locale

data class WorkoutEntry(val path: String, val document: DocumentView, val hash: String) {
    val title: String get() = document.heading?.title?.ifBlank { null }
        ?: path.substringAfterLast('/').removeSuffix(".workout.md")
    val date: LocalDate? get() = document.heading?.date?.let(VaultDay::parse)
        ?: document.meta("date")?.let(VaultDay::parse)
        ?: document.heading?.title?.let(::proseDate)
        ?: VaultDay.parse(path.substringAfterLast('/').take(10))
    val duration: Double? get() = document.meta("duration")?.let(::durationSeconds)
    val stats: WorkoutStats get() = WorkoutStats.from(document)
}

data class WorkoutStats(val sets: Int, val reps: Long, val volumeKg: Double, val distanceM: Double) {
    companion object {
        fun from(document: DocumentView): WorkoutStats {
            val sets = document.exercises.flatMap { it.sets }.filterNot { it.warmup }
            val lifts = sets.mapNotNull { it.body as? SetBodyView.Load }
            val distance = sets.sumOf { record ->
                when (val body = record.body) {
                    is SetBodyView.Cardio -> distanceMetres(body.distance)
                    is SetBodyView.Distance -> distanceMetres(body.distance)
                    else -> null
                } ?: 0.0
            }
            return WorkoutStats(sets.size, lifts.sumOf { it.reps.toLong() },
                lifts.filter { it.unit != SetUnitView.BODYWEIGHT }.sumOf { WeightUnit.kilograms(it.weight ?: 0.0, it.unit) * it.reps.toDouble() }, distance)
        }
    }
}

data class PersonalRecord(
    val exercise: String, val performance: SetPerformance, val date: LocalDate?, val path: String,
) {
    internal val key get() = exercise.exerciseKey() to performance.kind
}
data class WorkoutPeriod(
    val start: LocalDate, val sessions: Int, val reps: Long = 0, val volumeKg: Double = 0.0,
)
data class ExerciseVisit(val workout: WorkoutEntry, val sets: List<SetRecord>)

class HistoryIndex(val workouts: List<WorkoutEntry>) {
    private val visits = workouts.flatMap { workout ->
        workout.document.exercises.groupBy { it.name.exerciseKey() }.map { (key, exercises) ->
            key to ExerciseVisit(workout, exercises.flatMap { it.sets })
        }
    }.groupBy({ it.first }, { it.second })

    fun exercise(name: String): List<ExerciseVisit> = visits[name.exerciseKey()].orEmpty()

    internal fun exercise(exercise: Exercise): List<ExerciseVisit> {
        val names = (listOf(exercise.name) + exercise.aliases).distinctBy(String::exerciseKey)
        if (names.size == 1) return exercise(exercise.name)
        val sessions = names.flatMap { exercise(it) }.groupBy { it.workout.path }
        return workouts.mapNotNull { workout ->
            sessions[workout.path]?.let { ExerciseVisit(workout, it.flatMap(ExerciseVisit::sets)) }
        }
    }

    internal fun hasLogged(exercise: Exercise): Boolean =
        (listOf(exercise.name) + exercise.aliases).any { name -> exercise(name).any { it.sets.isNotEmpty() } }
    fun previous(workout: ActiveWorkout, index: Int): List<SetRecord> {
        val exercises = workout.document.exercises
        val name = exercises[index].name
        val key = name.exerciseKey()
        val occurrence = exercises.take(index).count { it.name.exerciseKey() == key }
        return previous(name, occurrence)
    }

    fun previous(name: String, occurrence: Int): List<SetRecord> {
        val key = name.exerciseKey()
        return workouts.firstNotNullOfOrNull { workout ->
            workout.document.exercises.filter { it.name.exerciseKey() == key }
                .getOrNull(occurrence)?.sets?.filterNot { it.warmup }?.takeIf { it.isNotEmpty() }
        }.orEmpty()
    }

    fun weekly(today: LocalDate, count: Int = 8): List<WorkoutPeriod> =
        periods(count, today.with(previousOrSame(DayOfWeek.MONDAY)), { it.minusWeeks(1) }) {
            it.with(previousOrSame(DayOfWeek.MONDAY))
        }

    fun monthly(today: LocalDate, count: Int = 6): List<WorkoutPeriod> =
        periods(count, today.withDayOfMonth(1), { it.minusMonths(1) }) { it.withDayOfMonth(1) }

    internal val workoutsByDay: Map<LocalDate, List<WorkoutEntry>> by lazy {
        workouts.mapNotNull { entry -> entry.date?.let { it to entry } }.groupBy({ it.first }, { it.second })
    }

    fun calendar(month: YearMonth): Map<LocalDate, List<WorkoutEntry>> =
        workoutsByDay.filterKeys { YearMonth.from(it) == month }

    val records: List<PersonalRecord> by lazy {
        workouts.flatMap(::recordsIn)
            .groupBy(PersonalRecord::key).values
            .mapNotNull(::bestRecord)
            .sortedWith(compareBy({ it.key.first }, { it.key.second }))
    }

    internal val strengthEstimates: Map<String, PersonalRecord> by lazy {
        visits.mapNotNull { (key, exerciseVisits) ->
            val estimate = exerciseVisits.asSequence().flatMap { visit ->
                visit.sets.asSequence().mapNotNull { SetPerformance.from(it) as? SetPerformance.Strength }
                    .map { it to visit.workout }
            }.maxByOrNull { (set, _) -> set.estimatedKg }
            estimate?.let { (set, entry) -> key to PersonalRecord(key, set, entry.date, entry.path) }
        }.toMap()
    }

    fun newRecords(workout: WorkoutEntry): List<PersonalRecord> {
        val prior = records.associateBy(PersonalRecord::key)
        return recordsIn(workout).groupBy(PersonalRecord::key).mapNotNull { (key, values) ->
            val baseline = prior[key] ?: return@mapNotNull null
            bestRecord(values)?.takeIf { it.performance.beats(baseline.performance) }
        }
    }

    private fun periods(
        count: Int,
        latest: LocalDate,
        previous: (LocalDate) -> LocalDate,
        key: (LocalDate) -> LocalDate,
    ): List<WorkoutPeriod> {
        val buckets = workouts.mapNotNull { entry -> entry.date?.let { key(it) to entry.stats } }
            .groupBy({ it.first }, { it.second })
        return generateSequence(latest, previous).take(count).map { date ->
            val stats = buckets[date].orEmpty()
            WorkoutPeriod(date, stats.size, stats.sumOf { it.reps }, stats.sumOf { it.volumeKg })
        }.toList().asReversed()
    }

    private fun recordsIn(workout: WorkoutEntry): List<PersonalRecord> = workout.document.exercises.flatMap { exercise ->
        exercise.sets.mapNotNull { set ->
            SetPerformance.from(set)?.let { PersonalRecord(exercise.name, it, workout.date, workout.path) }
        }
    }
}

private fun bestRecord(records: List<PersonalRecord>): PersonalRecord? =
    records.reduceOrNull { best, candidate ->
        if (candidate.performance.beats(best.performance)) candidate else best
    }

private val legacyDateFormats = listOf("d MMM uuuu", "d MMMM uuuu", "MMM d, uuuu", "MMMM d, uuuu")
    .map { DateTimeFormatter.ofPattern(it, Locale.ENGLISH).withResolverStyle(ResolverStyle.STRICT) }
private val legacyDatePrefix = Regex("^(?:\\d{1,2} [A-Za-z]+ \\d{4}|[A-Za-z]+ \\d{1,2}, \\d{4})(?= |$)")
private fun proseDate(title: String): LocalDate? = legacyDatePrefix.find(title)?.value?.let { prefix ->
    legacyDateFormats.firstNotNullOfOrNull { runCatching { LocalDate.parse(prefix, it) }.getOrNull() }
}

fun LocalDate.humanDate(): String = format(DateTimeFormatter.ofPattern("EEE, d MMM uuuu"))
