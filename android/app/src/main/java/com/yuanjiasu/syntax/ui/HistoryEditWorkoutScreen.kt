package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.SavedWorkoutEdit
import com.yuanjiasu.syntax.domain.SetAnnotation
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.clock
import com.yuanjiasu.syntax.domain.humanDate
import com.yuanjiasu.syntax.domain.label
import com.yuanjiasu.syntax.domain.mode
import com.yuanjiasu.syntax.domain.sessionNote
import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.SetRecord

/** What the saved-workout editor has open; exercises are named by position in the file. */
internal sealed interface SavedEditPrompt {
    data object Title : SavedEditPrompt
    data object Date : SavedEditPrompt
    data object Duration : SavedEditPrompt
    data object Note : SavedEditPrompt
    data object Arrange : SavedEditPrompt
    data object AddExercise : SavedEditPrompt
    data class Replace(val exercise: Int) : SavedEditPrompt
    data class Remove(val exercise: Int) : SavedEditPrompt
    data class AddSet(val exercise: Int) : SavedEditPrompt
    data class EditSet(val exercise: Int, val set: SetRecord) : SavedEditPrompt
    data class Annotate(val exercise: Int, val set: SetRecord, val ordinal: Int) : SavedEditPrompt
}

/** Edits a finished workout in place: details, note, exercises and sets, each saved as it changes. */
@Composable
internal fun HistoryEditWorkoutScreen(entry: WorkoutEntry, model: SyntaxViewModel, done: () -> Unit) {
    var prompt by remember(entry.path) { mutableStateOf<SavedEditPrompt?>(null) }
    var error by remember(entry.path) { mutableStateOf<String?>(null) }
    val enabled = !model.busy
    val exercises = entry.document.exercises
    val keys = remember(exercises) {
        val occurrences = mutableMapOf<String, Int>()
        exercises.map { exercise ->
            val heading = exercise.rawHeading
            val occurrence = occurrences.getOrDefault(heading, 0)
            occurrences[heading] = occurrence + 1
            "$occurrence:$heading"
        }
    }
    fun edit(change: () -> SavedWorkoutEdit) {
        error = null
        model.editSaved(entry, change, { error = it }) { prompt = null }
    }
    fun open(next: SavedEditPrompt) {
        error = null
        prompt = next
    }
    BackHandler { if (enabled) done() }
    PageHeader("Edit workout", back = { if (enabled) done() }) {
        if (exercises.size > 1) {
            TextButton(onClick = { open(SavedEditPrompt.Arrange) }, enabled = enabled) { Text("Arrange") }
        }
        TextButton(onClick = done, enabled = enabled) { Text(stringResource(R.string.ui_done)) }
    }
    LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
        item { WorkoutDetailsCard(entry, enabled, ::open) }
        if (prompt == null) error?.let { item { Text(it, color = colors[Tone.Red]) } }
        itemsIndexed(exercises, key = { index, _ -> keys[index] }) { position, exercise ->
            EditableExerciseCard(exercise, position, model, enabled, Modifier.animateItem(), ::open,
                deleteSet = { set -> edit { SavedWorkoutEdit.DeleteSet(position, set.index) } })
        }
        item {
            PrimaryButton(stringResource(R.string.ui_add_exercise), { open(SavedEditPrompt.AddExercise) }, Modifier.fillMaxWidth(), enabled) {
                Icon(Icons.Filled.Add, null, Modifier.size(18.dp))
            }
        }
    }
    prompt?.let { shown ->
        SavedEditPrompts(shown, entry, model, error, { if (enabled) prompt = null }, { prompt = null }, ::edit)
    }
}

@Composable
private fun WorkoutDetailsCard(entry: WorkoutEntry, enabled: Boolean, open: (SavedEditPrompt) -> Unit) {
    SyntaxCard(padding = Space.md) {
        DetailRow(stringResource(R.string.ui_title), entry.title, enabled) { open(SavedEditPrompt.Title) }
        Rule()
        DetailRow("Date", entry.date?.humanDate() ?: "Not set", enabled) { open(SavedEditPrompt.Date) }
        Rule()
        DetailRow("Duration", entry.duration?.let { clock(it.toLong()) } ?: "Not set", enabled) {
            open(SavedEditPrompt.Duration)
        }
        Rule()
        DetailRow("Session note", entry.document.sessionNote ?: "Add note", enabled) { open(SavedEditPrompt.Note) }
    }
}

@Composable
private fun DetailRow(label: String, value: String, enabled: Boolean, edit: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(enabled, onClickLabel = "Edit $label", onClick = edit),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.md)) {
        Text(label, color = colors[Tone.Ink2], style = MaterialTheme.typography.bodyMedium)
        Text(value, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, maxLines = 3,
            textAlign = androidx.compose.ui.text.style.TextAlign.End)
    }
}

@Composable
private fun EditableExerciseCard(
    exercise: ExerciseRecord, position: Int, model: SyntaxViewModel, enabled: Boolean, modifier: Modifier,
    open: (SavedEditPrompt) -> Unit, deleteSet: (SetRecord) -> Unit,
) {
    SyntaxCard(modifier = modifier, padding = Space.md) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
            Thumb(model.exercise(exercise.name), Modifier.size(42.dp))
            Text(exercise.name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            ExerciseEditMenu(exercise.name, enabled, { open(SavedEditPrompt.Replace(position)) }) {
                open(SavedEditPrompt.Remove(position))
            }
        }
        exercise.sets.forEachIndexed { ordinal, set ->
            EditableSetRow(set, ordinal + 1, model.settings.unit, enabled,
                edit = { open(SavedEditPrompt.EditSet(position, set)) },
                annotate = { open(SavedEditPrompt.Annotate(position, set, ordinal + 1)) },
                delete = { deleteSet(set) })
        }
        SecondaryButton("+ " + stringResource(R.string.ui_add_set), { open(SavedEditPrompt.AddSet(position)) }, Modifier.fillMaxWidth(), enabled)
    }
}

@Composable
private fun ExerciseEditMenu(name: String, enabled: Boolean, replace: () -> Unit, remove: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { menu = true }, enabled = enabled) { Icon(Icons.Filled.MoreVert, "$name options") }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(text = { Text(stringResource(R.string.ui_replace_exercise)) }, onClick = { menu = false; replace() })
            DropdownMenuItem(text = { Text(stringResource(R.string.ui_remove_exercise), color = colors[Tone.Red]) },
                onClick = { menu = false; remove() })
        }
    }
}

@Composable
private fun EditableSetRow(
    set: SetRecord, ordinal: Int, unit: WeightUnit, enabled: Boolean,
    edit: () -> Unit, annotate: () -> Unit, delete: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    val editable = enabled && set.mode() != null
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).clickable(editable, onClickLabel = "Edit set $ordinal", onClick = edit),
            verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Text("$ordinal · " + (if (set.warmup) "W · " else "") + set.label(unit))
            SetAnnotation.of(set).label?.let { Muted(it) }
        }
        Box {
            IconButton(onClick = { menu = true }, enabled = enabled) { Icon(Icons.Filled.MoreVert, "Set $ordinal options") }
            DropdownMenu(menu, { menu = false }) {
                DropdownMenuItem(text = { Text("Edit set") }, enabled = editable, onClick = { menu = false; edit() })
                DropdownMenuItem(text = { Text("RPE & note") }, enabled = editable, onClick = { menu = false; annotate() })
                DropdownMenuItem(text = { Text(stringResource(R.string.ui_delete_set), color = colors[Tone.Red]) },
                    onClick = { menu = false; delete() })
            }
        }
    }
}
