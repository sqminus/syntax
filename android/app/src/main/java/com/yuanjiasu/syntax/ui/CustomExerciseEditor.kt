package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.CustomExerciseDraft
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.ExerciseKind
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.taxonomyToken
import com.yuanjiasu.syntax.domain.taxonomyLabel

@Composable
internal fun CustomExerciseEditor(model: SyntaxViewModel, exercise: Exercise?, dismiss: () -> Unit, saved: (String) -> Unit) {
    val sourceVault = rememberSaveable { model.vaultId }
    val revision = rememberSaveable { model.vault.snapshot.customRevision.orEmpty() }
    var name by rememberSaveable { mutableStateOf(exercise?.name.orEmpty()) }
    var kind by rememberSaveable { mutableStateOf(exercise?.kind ?: ExerciseKind.Compound) }
    var mode by rememberSaveable { mutableStateOf(exercise?.mode ?: kind.defaultMode) }
    var primary by rememberSaveable { mutableStateOf(exercise?.primary.orEmpty().joinToString(", ")) }
    var secondary by rememberSaveable { mutableStateOf(exercise?.secondary.orEmpty().joinToString(", ")) }
    var equipment by rememberSaveable { mutableStateOf(exercise?.equipment.orEmpty()) }
    var notes by rememberSaveable { mutableStateOf(exercise?.instructions.orEmpty().joinToString("\n")) }
    val primaryTokens = taxonomyTokens(primary).map(::canonicalMuscle).distinct()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = { if (!model.busy) dismiss() },
        title = { Text(if (exercise == null) "New exercise" else "Edit exercise") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                ExerciseField("Name", name, { name = it }, enabled = !model.busy)
                ExerciseChoice("Category", kind, ExerciseKind.entries, { it.token.taxonomyLabel() }, !model.busy) {
                    kind = it
                    mode = it.defaultMode
                }
                ExerciseChoice("Set mode", mode, SetMode.entries, { it.label }, !model.busy) { mode = it }
                ExerciseField("Primary muscles", primary, { primary = it }, "e.g. chest, triceps", !model.busy)
                ExerciseField("Secondary muscles", secondary, { secondary = it }, "Optional, comma-separated", !model.busy)
                ExerciseField("Equipment", equipment, { equipment = it }, "Optional, comma-separated", !model.busy)
                OutlinedTextField(notes, { notes = it }, Modifier.fillMaxWidth(), label = { Text("Notes") },
                    minLines = 2, enabled = !model.busy)
                problem?.let { Text(it, color = colors[Tone.Red]) }
            }
        },
        confirmButton = {
            TextButton(enabled = !model.busy && name.isNotBlank() && kind.acceptsPrimaryMuscles(primaryTokens),
                onClick = {
                    val draft = CustomExerciseDraft(name, kind, mode, primaryTokens,
                        taxonomyTokens(secondary).map(::canonicalMuscle).distinct(), taxonomyTokens(equipment),
                        notes.lines().map(String::trim).filter(String::isNotEmpty))
                    model.saveCustomExercise(draft, exercise?.name, revision.ifEmpty { null }, sourceVault, { problem = it }, saved)
                }) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = dismiss, enabled = !model.busy) { Text("Cancel") } },
    )
}

@Composable
private fun ExerciseField(label: String, value: String, change: (String) -> Unit, hint: String? = null, enabled: Boolean) {
    OutlinedTextField(value, change, Modifier.fillMaxWidth(), label = { Text(label) },
        placeholder = hint?.let { { Text(it) } }, singleLine = true, enabled = enabled)
}

@Composable
private fun <T> ExerciseChoice(
    label: String, value: T, options: List<T>, display: (T) -> String, enabled: Boolean, choose: (T) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    Column {
        SectionLabel(label)
        Box {
            SecondaryButton(display(value), { expanded = true }, Modifier.fillMaxWidth(), enabled)
            DropdownMenu(expanded, { expanded = false }) {
                options.forEach { option ->
                    DropdownMenuItem(text = { Text(display(option)) }, onClick = { expanded = false; choose(option) })
                }
            }
        }
    }
}

private fun canonicalMuscle(token: String): String = when (token) {
    "pecs" -> "chest"
    "abs", "abdominals" -> "core"
    else -> token
}

private fun taxonomyTokens(text: String): List<String> =
    text.split(',').map { it.taxonomyToken() }.filter(String::isNotEmpty).distinct()

@Composable
internal fun CustomExerciseActions(
    exercise: Exercise, model: SyntaxViewModel, saved: (String) -> Unit, deleted: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    var editing by rememberSaveable(exercise.name) { mutableStateOf(false) }
    var deleting by rememberSaveable(exercise.name) { mutableStateOf(false) }
    Box {
        IconButton(onClick = { menu = true }, enabled = !model.busy) {
            Icon(Icons.Filled.MoreVert, "Exercise actions")
        }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(text = { Text("Edit exercise") }, onClick = { menu = false; editing = true })
            DropdownMenuItem(text = { Text("Delete exercise") }, onClick = { menu = false; deleting = true })
        }
    }
    if (editing) CustomExerciseEditor(model, exercise, { editing = false }) { name ->
        editing = false
        saved(name)
    }
    if (deleting) {
        val originalRevision = rememberSaveable { model.vault.snapshot.customRevision.orEmpty() }
        val sourceVault = rememberSaveable { model.vaultId }
        Confirm("Delete exercise?", "This deletes the custom entry for “${exercise.name}”. Logged sets stay in History.",
            "Delete", { deleting = false }, {
                deleting = false
                model.deleteCustomExercise(exercise.name, originalRevision.ifEmpty { null }, sourceVault, deleted)
            }, destructive = true, busy = model.busy)
    }
}
