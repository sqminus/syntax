package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.domain.PlateCalculator
import com.yuanjiasu.syntax.domain.quantity

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.ExerciseDraft
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.SetRecord

@Composable
internal fun ExerciseSetCard(
    model: SyntaxViewModel,
    exercise: Exercise,
    record: ExerciseRecord,
    draft: ExerciseDraft,
    index: Int,
    enabled: Boolean,
    replace: () -> Unit,
    remove: () -> Unit,
    guide: () -> Unit,
    collapsed: Boolean,
    toggleCollapsed: () -> Unit,
    focus: () -> Unit,
    supersetLabel: String?,
    editSuperset: (() -> Unit)?,
    unlinkSuperset: (() -> Unit)?,
    selected: GymSelection?,
    select: (GymSelection?) -> Unit,
    editLogged: (SetRecord) -> Unit,
    onLogged: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val previous = if (collapsed) emptyList() else {
        model.workout?.let { model.vault.snapshot.history.previous(it, index) }.orEmpty()
    }
    val mutable = enabled && !model.busy
    var plates by remember { mutableStateOf(false) }
    var records by remember { mutableStateOf(false) }

    val title = LocalCatalogLanguage.current.name(exercise)
    val collapseLabel = stringResource(if (collapsed) R.string.exercise_expand else R.string.exercise_collapse, title)
    val rotation by animateFloatAsState(if (collapsed) 180f else 0f, label = "Collapse chevron")
    SyntaxCard(modifier.animateContentSize(), padding = Space.md) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.md), verticalAlignment = Alignment.CenterVertically) {
            Thumb(exercise, Modifier.size(42.dp).clickable(onClick = guide))
            Column(Modifier.weight(1f).heightIn(min = 48.dp)
                .clickable(enabled = mutable, onClickLabel = collapseLabel, onClick = toggleCollapsed),
                verticalArrangement = Arrangement.Center) {
                Text(supersetLabel?.let { "$it · $title" } ?: title,
                    style = MaterialTheme.typography.titleMedium)
                if (collapsed) Muted("${record.sets.size} / ${record.sets.size + draft.rows.size} sets")
                draft.target?.let {
                    val label = if (model.workout?.nextDigest != null) stringResource(R.string.ui_up_next) else "Target"
                    Muted("$label · $it")
                }
            }
            IconButton(onClick = toggleCollapsed, enabled = mutable) {
                Icon(Icons.Filled.KeyboardArrowUp, collapseLabel, Modifier.rotate(rotation))
            }
            ExerciseSetMenu(title, mutable, replace, remove, guide, focus, editSuperset, unlinkSuperset,
                plates = if (draft.mode == SetMode.Strength) ({ plates = true }) else null,
                records = { select(null); records = true }) {
                model.mode(index, it)
            }
        }
        if (!collapsed) {
            SetRows(model, record, draft, index, previous, mutable, selected, select, {
                select(null)
                editLogged(it)
            }, onLogged)
            if (enabled) SecondaryButton("+ " + stringResource(R.string.ui_add_set), { model.addSet(index) }, Modifier.fillMaxWidth(), mutable)
        }
    }
    if (plates) CardPlateCalculator(model, record, draft, index) { plates = false }
    if (records) ExerciseRecordsSheet(model, exercise) { records = false }
}

/** Seeds from the last logged weight and fills the next pending row's weight. */
@Composable
private fun CardPlateCalculator(
    model: SyntaxViewModel, record: ExerciseRecord, draft: ExerciseDraft, index: Int, dismiss: () -> Unit,
) {
    val (weight, unit) = PlateCalculator.seed(record, model.settings.unit)
    val target = draft.rows.firstOrNull { !it.warmup } ?: draft.rows.firstOrNull()
    PlateCalculatorSheet(weight, unit, dismiss, target?.let { row ->
        { loaded, chosen ->
            model.changeInput(index, row.id) { it.copy(first = quantity(loaded), firstEntered = true, massUnit = chosen) }
            dismiss()
        }
    })
}

@Composable
private fun ExerciseSetMenu(
    name: String, enabled: Boolean, replace: () -> Unit, remove: () -> Unit, guide: () -> Unit,
    focus: () -> Unit, editSuperset: (() -> Unit)?, unlinkSuperset: (() -> Unit)?, plates: (() -> Unit)?,
    records: () -> Unit, setMode: (SetMode) -> Unit,
) {
    var options by remember { mutableStateOf(false) }
    var modeMenu by remember { mutableStateOf(false) }
    fun close() { options = false; modeMenu = false }
    Box {
        IconButton(onClick = { options = true }) { Icon(Icons.Filled.MoreVert, stringResource(R.string.exercise_options, name)) }
        // Set type swaps this menu's items instead of opening a second popup over it.
        DropdownMenu(options, ::close) {
            if (modeMenu) SetModeItems(enabled) { close(); setMode(it) }
            else {
                DropdownMenuItem(text = { Text("Do next") }, enabled = enabled, onClick = { close(); focus() })
                if (editSuperset != null) {
                    DropdownMenuItem(text = { Text(if (unlinkSuperset == null) "Create superset" else "Edit superset") },
                        enabled = enabled, onClick = { close(); editSuperset() })
                }
                if (unlinkSuperset != null) {
                    DropdownMenuItem(text = { Text("Remove from superset") }, enabled = enabled,
                        onClick = { close(); unlinkSuperset() })
                }
                DropdownMenuItem(text = { Text("Form guide") }, onClick = { close(); guide() })
                if (plates != null) DropdownMenuItem(text = { Text("Plate calculator") }, onClick = { close(); plates() })
                DropdownMenuItem(text = { Text(ExerciseRecordsCopy.MENU) }, onClick = { close(); records() })
                DropdownMenuItem(text = { Text(stringResource(R.string.ui_replace_exercise)) }, enabled = enabled,
                    onClick = { close(); replace() })
                DropdownMenuItem(text = { Text("Set type") }, enabled = enabled, onClick = { modeMenu = true })
                DropdownMenuItem(text = { Text(stringResource(R.string.ui_remove_exercise), color = colors[Tone.Red]) }, enabled = enabled,
                    onClick = { close(); remove() })
            }
        }
    }
}

@Composable
private fun SetModeItems(enabled: Boolean, choose: (SetMode) -> Unit) {
    SetMode.entries.forEach { mode ->
        DropdownMenuItem(text = { Text(mode.label) }, enabled = enabled, onClick = { choose(mode) })
    }
}
