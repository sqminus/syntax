package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.HeadingEdit
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetSpec
import com.yuanjiasu.syntax.sdk.WorkoutCommand
import java.time.LocalDate

/** One change to a finished workout file, written through the SDK or a verified header-line edit. */
sealed interface SavedWorkoutEdit {
    fun apply(source: String, sdk: WorkoutSdk): DocumentView

    data class Rename(val title: String) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) = sdk.heading(source, HeadingEdit.RenameWorkout(title))
    }

    data class SetDate(val day: LocalDate) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) = WorkoutHeaderEdit.Date(day).apply(source, sdk)
    }

    data class SetDuration(val seconds: Long) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk): DocumentView {
            require(seconds in 1..UInt.MAX_VALUE.toLong()) { "Enter a duration of at least one minute." }
            val existing = sdk.parse(source).meta("duration")
            return if (existing == null) sdk.heading(source, HeadingEdit.SetDuration(seconds.toUInt()))
            else WorkoutHeaderEdit.Duration(seconds).apply(source, sdk)
        }
    }

    data class SetNote(val note: String?) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) = WorkoutHeaderEdit.Note(note).apply(source, sdk)
    }

    data class AddSet(val exercise: Int, val spec: SetSpec) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) =
            sdk.apply(source, WorkoutCommand.AddSet(exercise.toUInt(), spec))
    }

    data class EditSet(val exercise: Int, val set: SetRecord, val spec: SetSpec) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk): DocumentView =
            if (spec == exactSpec(set)) sdk.parse(source)
            else sdk.apply(source, WorkoutCommand.EditSet(exercise.toUInt(), set.index, spec))
    }

    data class DeleteSet(val exercise: Int, val set: UInt) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) =
            sdk.apply(source, WorkoutCommand.DeleteSet(exercise.toUInt(), set))
    }

    data class AddExercises(val names: List<String>) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) = sdk.heading(source, HeadingEdit.AppendExercises(names))
    }

    data class ReplaceExercise(val exercise: Int, val name: String) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) =
            sdk.heading(source, HeadingEdit.RenameExercise(exercise.toUInt(), name))
    }

    /** Sets go with the exercise; the caller confirms first when it has any. */
    data class RemoveExercise(val exercise: Int) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk): DocumentView {
            val sets = sdk.parse(source).exercises.getOrNull(exercise)?.sets
            requireNotNull(sets) { "That exercise is no longer in this workout." }
            val cleared = sets.asReversed().fold(source) { text, set ->
                sdk.apply(text, WorkoutCommand.DeleteSet(exercise.toUInt(), set.index)).formatted
            }
            return sdk.heading(cleared, HeadingEdit.RemoveEmptyExercise(exercise.toUInt()))
        }
    }

    data class ArrangeExercises(val order: List<Int>) : SavedWorkoutEdit {
        override fun apply(source: String, sdk: WorkoutSdk) = reorderExercises(source, sdk, order)
    }
}

/** Reads minutes as `90`, `1:30` (h:mm) or `1h 30min`; returns seconds. */
fun durationInputSeconds(text: String): Long? {
    val clean = text.trim().lowercase()
    if (clean.isEmpty()) return null
    clean.toLongOrNull()?.let { return (it * 60).takeIf { minutes -> minutes > 0 } }
    Regex("""(\d+):(\d{2})""").matchEntire(clean)?.let { match ->
        val (hours, minutes) = match.destructured
        if (minutes.toInt() >= 60) return null
        return (hours.toLong() * 3600 + minutes.toLong() * 60).takeIf { it > 0 }
    }
    return durationSeconds(clean)?.toLong()?.takeIf { it > 0 }
}
