package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.WorkoutCommand
import com.yuanjiasu.syntax.sdk.HeadingEdit
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.util.UUID

data class ExerciseDraft(
    val id: String = UUID.randomUUID().toString(),
    val mode: SetMode,
    val rows: List<SetInput>,
    val target: String? = null,
    val distanceUnit: DistanceUnit? = null,
) {
    fun resolveRow(
        rowIndex: Int,
        loggedSets: List<SetRecord>,
        previousSets: List<SetRecord>,
        defaultUnit: WeightUnit,
    ): SetInput {
        val row = rows[rowIndex]
        if (row.warmup || (mode != SetMode.Strength && mode != SetMode.Bodyweight)) return row
        val lastLogged = lastWorkingSet(loggedSets)
        val matchingPrevious = workingSets(previousSets)
        val loggedWorkingCount = workingSets(loggedSets).size
        val prescription = target?.let(SetPrescription::parse)
            ?.takeUnless { it.measure is SetPrescription.Measure.Reps && mode.hasTime }
        val defaultPrescribed = prescription?.input(defaultUnit)

        fun previousFor(idx: Int): SetRecord? {
            val workingIdx = loggedWorkingCount + rows.take(idx).count { !it.warmup }
            return matchingPrevious.getOrNull(workingIdx) ?: matchingPrevious.lastOrNull()
        }

        fun hasOwnFirst(input: SetInput, prescribed: SetInput?): Boolean =
            input.firstEntered || (
                input.first.isNotEmpty()
                    && input.first != (prescribed?.first ?: "")
                    && input.first != (defaultPrescribed?.first ?: "")
                )

        fun hasOwnSecond(input: SetInput, prescribed: SetInput?): Boolean =
            input.secondEntered || (
                input.second.isNotEmpty()
                    && input.second != (prescribed?.second ?: "")
                    && input.second != (defaultPrescribed?.second ?: "")
                )

        fun resolveBase(target: SetInput, idx: Int): SetInput {
            val effectiveUnit = target.massUnit ?: defaultUnit
            val prescribed = prescription?.input(effectiveUnit)
            val loggedValues = lastLogged?.let { SetInput.from(it, effectiveUnit) }
            val prevValues = previousFor(idx)?.takeIf { it.mode() == mode }?.let { SetInput.from(it, effectiveUnit) }
            val first = when {
                hasOwnFirst(target, prescribed) -> target.first
                loggedValues != null && loggedValues.first.isNotEmpty() -> loggedValues.first
                target.first.isNotEmpty() -> target.first
                prevValues != null -> prevValues.first
                else -> ""
            }
            val second = when {
                hasOwnSecond(target, prescribed) -> target.second
                loggedValues != null && loggedValues.second.isNotEmpty() -> loggedValues.second
                target.second.isNotEmpty() -> target.second
                prevValues != null -> prevValues.second
                else -> ""
            }
            return target.copy(first = first, second = second)
        }

        val activeIndex = rows.indexOfFirst { !it.warmup }
        if (activeIndex < 0 || rowIndex <= activeIndex) {
            return resolveBase(row, rowIndex)
        }

        val activeResolved = resolveBase(rows[activeIndex], activeIndex)
        val effectiveUnit = row.massUnit ?: activeResolved.massUnit ?: defaultUnit
        val prescribed = prescription?.input(effectiveUnit)
        val loggedValues = lastLogged?.let { SetInput.from(it, effectiveUnit) }
        val prevValues = previousFor(rowIndex)?.takeIf { it.mode() == mode }?.let { SetInput.from(it, effectiveUnit) }
        val first = when {
            hasOwnFirst(row, prescribed) -> row.first
            activeResolved.first.isNotEmpty() -> activeResolved.first
            loggedValues != null && loggedValues.first.isNotEmpty() -> loggedValues.first
            row.first.isNotEmpty() -> row.first
            prevValues != null -> prevValues.first
            else -> ""
        }
        val second = when {
            hasOwnSecond(row, prescribed) -> row.second
            activeResolved.second.isNotEmpty() -> activeResolved.second
            loggedValues != null && loggedValues.second.isNotEmpty() -> loggedValues.second
            row.second.isNotEmpty() -> row.second
            prevValues != null -> prevValues.second
            else -> ""
        }
        return row.copy(
            first = first,
            second = second,
            massUnit = row.massUnit ?: activeResolved.massUnit,
        )
    }

    fun resolved(row: SetInput, current: SetRecord?, previous: SetRecord?, unit: WeightUnit): SetInput {
        if (row.warmup || (mode != SetMode.Strength && mode != SetMode.Bodyweight)) return row
        val source = current ?: previous?.takeIf { it.mode() == mode } ?: return row
        val values = SetInput.from(source, row.massUnit ?: unit)
        return row.copy(
            first = if (row.firstEntered) row.first else row.first.ifEmpty { values.first },
            second = if (row.secondEntered) row.second else row.second.ifEmpty { values.second },
        )
    }
}

internal fun ExerciseDraft.lastWorkingSet(sets: List<SetRecord>): SetRecord? =
    sets.lastOrNull { !it.warmup && it.mode() == mode }

internal fun ExerciseDraft.workingSets(sets: List<SetRecord>): List<SetRecord> =
    sets.filter { !it.warmup && it.mode() == mode }

/**
 * 1-based set number for the row at [position] in the combined logged+draft sequence,
 * skipping any preceding warmup rows so warmups never shift working-set numbering.
 */
internal fun ExerciseDraft.workingSetNumber(sets: List<SetRecord>, position: Int): Int =
    (sets.map { it.warmup } + rows.map { it.warmup }).take(position).count { !it } + 1

data class ActiveWorkout(
    val id: String,
    val vaultId: String,
    val startedAt: Instant?,
    val date: LocalDate,
    val path: String,
    val document: DocumentView,
    val exercises: List<ExerciseDraft> = emptyList(),
    val nextDigest: String? = null,
    /** The `schedule.md` day this workout was started from; marked completed on finish. */
    val scheduleDate: String? = null,
    val scheduleRevision: String? = null,
    val finishAt: Instant? = null,
    val inputUnit: WeightUnit = WeightUnit.Kg,
    val layout: ActiveExerciseLayout = ActiveExerciseLayout(),
    val file: ActiveWorkoutFile = ActiveWorkoutFile.Staged,
) {
    val title get() = document.heading?.title?.ifBlank { null } ?: "Workout"
    val canFinish get() = document.exercises.any { it.sets.isNotEmpty() }
    val isStaged get() = file == ActiveWorkoutFile.Staged
    val orderedExerciseIds get() = layout.orderedIds(exercises.map { it.id })

    fun elapsedSeconds(now: Instant): Long {
        val start = startedAt ?: return 0
        return Duration.between(start, finishAt ?: now).seconds.coerceAtLeast(0)
    }
}

sealed interface ActiveWorkoutFile {
    data object Staged : ActiveWorkoutFile
    data object LegacyJournal : ActiveWorkoutFile
    data class Checkpoint(val expectedDigest: String?) : ActiveWorkoutFile
}

data class PlannedExercise(
    val name: String,
    val mode: SetMode,
    val target: String? = null,
    val rowCount: Int? = null,
    val canonicalName: String = name,
    val distanceUnit: DistanceUnit? = null,
)

class ActiveWorkoutEditor(private val sdk: WorkoutSdk) {
    fun append(workout: ActiveWorkout, planned: List<PlannedExercise>): ActiveWorkout = workout.copy(
        document = sdk.heading(workout.document.formatted, HeadingEdit.AppendExercises(planned.map { it.name })),
        exercises = workout.exercises + planned.map { draft(it, workout.inputUnit) },
    )

    fun rename(workout: ActiveWorkout, title: String): ActiveWorkout = workout.copy(
        document = sdk.heading(workout.document.formatted, HeadingEdit.RenameWorkout(title)),
    )

    /** Logged sets belong to the old exercise, so they go with it; the caller confirms first. */
    fun replace(workout: ActiveWorkout, index: Int, picked: PlannedExercise): ActiveWorkout {
        val cleared = clearLogged(workout, index)
        return cleared.update(index) { draft(picked, workout.inputUnit).copy(id = it.id) }
            .copy(document = sdk.heading(cleared.document.formatted, HeadingEdit.RenameExercise(index.toUInt(), picked.name)))
    }

    fun remove(workout: ActiveWorkout, index: Int): ActiveWorkout {
        val exercises = workout.exercises.filterIndexed { i, _ -> i != index }
        return removeFromDocument(workout, index).copy(
            exercises = exercises,
            layout = workout.layout.reconcile(exercises.map { it.id }),
        )
    }

    fun log(
        workout: ActiveWorkout, index: Int, id: String, unit: WeightUnit,
        previous: List<SetRecord> = emptyList(),
        loggedAt: () -> Instant = Instant::now,
    ): ActiveWorkout {
        val draft = workout.exercises[index]
        val rowIndex = draft.rows.indexOfFirst { it.id == id }
        if (rowIndex < 0) return workout
        val sets = workout.document.exercises[index].sets
        val input = draft.resolveRow(rowIndex, sets, previous, unit)
        val document = sdk.apply(workout.document.formatted,
            WorkoutCommand.AddSet(index.toUInt(), input.spec(draft.mode, unit, workout.distanceUnit(index))))
        return workout.update(index) { it.copy(rows = it.rows.filterNot { row -> row.id == id }) }.copy(
            document = document,
            startedAt = workout.startedAt ?: loggedAt(),
        )
    }

    fun updateLogged(workout: ActiveWorkout, index: Int, set: SetRecord, input: SetInput, unit: WeightUnit): ActiveWorkout {
        return workout.copy(document = sdk.apply(workout.document.formatted,
            WorkoutCommand.EditSet(index.toUInt(), set.index, input.editedSpec(set, unit))))
    }

    fun setWarmup(workout: ActiveWorkout, index: Int, set: SetRecord): ActiveWorkout {
        val spec = exactSpec(set).copy(warmup = !set.warmup)
        return workout.copy(document = sdk.apply(workout.document.formatted,
            WorkoutCommand.EditSet(index.toUInt(), set.index, spec)))
    }

    fun annotateLogged(workout: ActiveWorkout, index: Int, set: SetRecord, annotation: SetAnnotation): ActiveWorkout {
        val spec = exactSpec(set).copy(rpe = annotation.rpe, note = annotation.note)
        return workout.copy(document = sdk.apply(workout.document.formatted,
            WorkoutCommand.EditSet(index.toUInt(), set.index, spec)))
    }

    fun sessionNote(workout: ActiveWorkout, note: String?): ActiveWorkout =
        workout.copy(document = WorkoutHeaderEdit.Note(note).apply(workout.document.formatted, sdk))

    fun deleteLogged(workout: ActiveWorkout, index: Int, set: UInt): ActiveWorkout = workout.copy(
        document = sdk.apply(workout.document.formatted, WorkoutCommand.DeleteSet(index.toUInt(), set)),
    )

    fun finish(workout: ActiveWorkout, now: Instant): ActiveWorkout {
        require(workout.canFinish) { "Log at least one set before finishing." }
        val cleaned = workout.document.exercises.indices.reversed()
            .filter { workout.document.exercises[it].sets.isEmpty() }
            .fold(workout, ::remove)
        val started = requireNotNull(workout.startedAt) { "The first logged set is missing its start time." }
        val end = now.coerceAtLeast(started.plusSeconds(1))
        val seconds = workout.elapsedSeconds(end).coerceAtMost(UInt.MAX_VALUE.toLong())
        val document = sdk.heading(cleaned.document.formatted, HeadingEdit.SetDuration(seconds.toUInt()))
        val finished = sdk.apply(document.formatted, WorkoutCommand.FinishWorkout)
        val expected = workout.document.exercises.filter { it.sets.isNotEmpty() }
        check(finished.exercises.map { it.name to it.sets } == expected.map { it.name to it.sets }) {
            "Finishing changed the logged sets."
        }
        return cleaned.copy(document = finished, finishAt = end)
    }

    private fun clearLogged(workout: ActiveWorkout, index: Int): ActiveWorkout =
        workout.document.exercises[index].sets.asReversed().fold(workout) { current, set ->
            deleteLogged(current, index, set.index)
        }

    private fun removeFromDocument(workout: ActiveWorkout, index: Int): ActiveWorkout {
        val cleared = clearLogged(workout, index)
        return cleared.copy(document = sdk.heading(cleared.document.formatted, HeadingEdit.RemoveEmptyExercise(index.toUInt())))
    }

    private fun draft(planned: PlannedExercise, unit: WeightUnit): ExerciseDraft {
        val prescription = planned.target?.let(SetPrescription::parse)
        val count = (planned.rowCount ?: prescription?.count ?: planned.mode.defaultDraftSets).coerceIn(1, 50)
        val mode = prescription?.exerciseMode(planned.mode) ?: planned.mode
        val values = prescription?.takeUnless { it.measure is SetPrescription.Measure.Reps && mode.hasTime }
        val rows = List(count) { values?.input(unit) ?: SetInput() }
        val distanceUnit = prescription?.distanceUnit ?: planned.distanceUnit
            ?: DistanceUnit.forExercise(planned.canonicalName, unit)
        return ExerciseDraft(mode = mode, rows = rows, target = planned.target, distanceUnit = distanceUnit)
    }
}

fun ActiveWorkout.update(index: Int, transform: (ExerciseDraft) -> ExerciseDraft): ActiveWorkout =
    copy(exercises = exercises.mapIndexed { i, exercise -> if (i == index) transform(exercise) else exercise })

fun ActiveWorkout.updateInput(index: Int, id: String, transform: (SetInput) -> SetInput): ActiveWorkout =
    update(index) { exercise -> exercise.copy(rows = exercise.rows.map { if (it.id == id) transform(it) else it }) }

fun ActiveWorkout.convertInputs(unit: WeightUnit): ActiveWorkout {
    if (inputUnit == unit) return this
    val converted = exercises.map { draft ->
        if (!draft.mode.hasWeight) draft else draft.copy(rows = draft.rows.map { row ->
            val entered = row.first.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() }
            if (entered == null || row.massUnit != null) row else {
                val kg = if (inputUnit == WeightUnit.Lb) entered * WeightUnit.KG_PER_LB else entered
                row.copy(first = quantity(unit.display(kg)))
            }
        })
    }
    return copy(exercises = converted, inputUnit = unit)
}

fun ActiveWorkout.distanceUnit(index: Int): DistanceUnit =
    exercises[index].distanceUnit ?: DistanceUnit.forExercise(document.exercises[index].name, inputUnit)

fun ActiveWorkout.toggleDistanceUnit(index: Int): ActiveWorkout {
    val next = distanceUnit(index).toggled(inputUnit)
    return update(index) { draft ->
        draft.copy(distanceUnit = next, rows = draft.rows.map {
            it.stripDistanceUnit(draft.mode).copy(distanceUnit = null)
        })
    }
}

internal val SetMode.defaultDraftSets: Int get() = if (this == SetMode.Strength || this == SetMode.Bodyweight) 4 else 1
