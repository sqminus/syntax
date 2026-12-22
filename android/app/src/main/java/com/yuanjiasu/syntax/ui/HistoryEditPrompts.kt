package com.yuanjiasu.syntax.ui

import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.SavedWorkoutEdit
import com.yuanjiasu.syntax.domain.SetAnnotation
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.durationInputSeconds
import com.yuanjiasu.syntax.domain.exactSpec
import com.yuanjiasu.syntax.domain.mode
import com.yuanjiasu.syntax.domain.sessionNote
import com.yuanjiasu.syntax.sdk.CardioLoadView
import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.MassUnitSpec
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

@Composable
internal fun SavedEditPrompts(
    prompt: SavedEditPrompt, entry: WorkoutEntry, model: SyntaxViewModel, error: String?,
    dismiss: () -> Unit, close: () -> Unit, edit: (() -> SavedWorkoutEdit) -> Unit,
) {
    val saving = model.busy
    val unit = model.settings.unit
    val exercises = entry.document.exercises
    when (prompt) {
        SavedEditPrompt.Title -> TextEntryDialog("Rename workout", "Workout name", entry.title, dismiss, saving, error) {
            edit { SavedWorkoutEdit.Rename(it) }
        }
        SavedEditPrompt.Date -> WorkoutDateDialog(entry.date ?: LocalDate.now(), dismiss) { day ->
            edit { SavedWorkoutEdit.SetDate(day) }
        }
        SavedEditPrompt.Duration -> TextEntryDialog("Duration", "Minutes, h:mm, 1h 30min or 45s",
            entry.duration?.let { if (it < 60) "${it.toLong()}s" else (it / 60).toLong().toString() }.orEmpty(),
            dismiss, saving, error) { text ->
            edit {
                SavedWorkoutEdit.SetDuration(
                    requireNotNull(durationInputSeconds(text)) { "Enter minutes, h:mm, 1h 30min or 45s." },
                )
            }
        }
        SavedEditPrompt.Note -> SessionNoteSheet(entry.document.sessionNote, saving, dismiss, error) { note ->
            edit { SavedWorkoutEdit.SetNote(note) }
        }
        SavedEditPrompt.Arrange -> {
            val rows = exercises.mapIndexed { position, exercise ->
                OrganizableExercise(position.toString(), exercise.name, "${exercise.sets.size} sets")
            }
            key(entry.hash) {
                ArrangeExercisesSheet(rows, saving, dismiss, error) { order ->
                    edit { SavedWorkoutEdit.ArrangeExercises(order.map(String::toInt)) }
                }
            }
        }
        SavedEditPrompt.AddExercise, is SavedEditPrompt.Replace -> {
            val replace = prompt as? SavedEditPrompt.Replace
            AddExerciseSheet(model.exercises, replace != null, dismiss) { picked ->
                close()
                if (replace == null) edit { SavedWorkoutEdit.AddExercises(picked.map { it.name }) }
                else edit { SavedWorkoutEdit.ReplaceExercise(replace.exercise, picked.single().name) }
            }
        }
        is SavedEditPrompt.Remove -> exercises.getOrNull(prompt.exercise)?.let { exercise ->
            Confirm("Remove ${exercise.name}?", loggedSetsRemoved(exercise.sets.size).takeIf { exercise.sets.isNotEmpty() }
                ?: "It will be removed from this workout.", "Remove", dismiss,
                { edit { SavedWorkoutEdit.RemoveExercise(prompt.exercise) } }, destructive = true, busy = saving)
        }
        is SavedEditPrompt.EditSet -> EditLoggedSet(prompt.set, unit, dismiss, saving, error) { input ->
            edit { SavedWorkoutEdit.EditSet(prompt.exercise, prompt.set, input.editedSpec(prompt.set, unit)) }
        }
        is SavedEditPrompt.Annotate -> SetNoteRpeSheet(prompt.ordinal, SetAnnotation.of(prompt.set), saving, dismiss, error) { note ->
            edit {
                SavedWorkoutEdit.EditSet(prompt.exercise, prompt.set,
                    exactSpec(prompt.set).copy(rpe = note.rpe, note = note.note))
            }
        }
        is SavedEditPrompt.AddSet -> exercises.getOrNull(prompt.exercise)?.let { exercise ->
            AddSavedSet(exercise, prompt.exercise, model, error, dismiss, edit)
        }
    }
}

@Composable
private fun AddSavedSet(
    exercise: ExerciseRecord, position: Int, model: SyntaxViewModel, error: String?,
    dismiss: () -> Unit, edit: (() -> SavedWorkoutEdit) -> Unit,
) {
    val unit = model.settings.unit
    val mode = exercise.sets.firstNotNullOfOrNull { it.mode() } ?: model.exercise(exercise.name).mode
    EditLoggedSet(templateSet(mode), unit, dismiss, model.busy, error, title = "Add set",
        initial = prefill(exercise, mode, unit), valid = { runCatching { it.spec(mode, unit) }.isSuccess }) { input ->
        edit { SavedWorkoutEdit.AddSet(position, input.spec(mode, unit)) }
    }
}

/** A blank set of [mode]; the add dialog reads its fields and distance unit from it. */
private fun templateSet(mode: SetMode): SetRecord {
    val body = when (mode) {
        SetMode.Strength -> SetBodyView.Load(0.0, SetUnitView.KG, false, 1u)
        SetMode.Bodyweight -> SetBodyView.Load(null, SetUnitView.BODYWEIGHT, false, 1u)
        SetMode.Timed -> SetBodyView.Timed("0:30")
        SetMode.Cardio -> SetBodyView.Cardio("", "", null)
        SetMode.LoadedDistance -> SetBodyView.Cardio("", "0:00", CardioLoadView(0.0, MassUnitSpec.KG))
    }
    return SetRecord(0u, "", false, null, null, body)
}

private fun prefill(exercise: ExerciseRecord, mode: SetMode, unit: com.yuanjiasu.syntax.domain.WeightUnit): SetInput {
    val last = exercise.sets.lastOrNull { !it.warmup && it.mode() == mode } ?: return SetInput()
    return SetInput.from(last, unit).copy(warmup = false, firstEntered = true, secondEntered = true)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun WorkoutDateDialog(initial: LocalDate, dismiss: () -> Unit, save: (LocalDate) -> Unit) {
    val state = rememberDatePickerState(initial.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
    DatePickerDialog(onDismissRequest = dismiss, confirmButton = {
        TextButton(onClick = {
            state.selectedDateMillis?.let { save(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()) }
        }, enabled = state.selectedDateMillis != null) { Text("Save") }
    }, dismissButton = { TextButton(onClick = dismiss) { Text("Cancel") } }) {
        DatePicker(state)
    }
}
