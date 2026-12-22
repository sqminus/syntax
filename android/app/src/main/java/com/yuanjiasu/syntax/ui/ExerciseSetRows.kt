package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxState
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.DistanceUnit
import com.yuanjiasu.syntax.domain.distanceUnit
import com.yuanjiasu.syntax.domain.readDistance
import com.yuanjiasu.syntax.domain.ExerciseDraft
import com.yuanjiasu.syntax.domain.GymField
import com.yuanjiasu.syntax.domain.GymKeypadState
import com.yuanjiasu.syntax.domain.SetAnnotation
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.lastWorkingSet
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.label
import com.yuanjiasu.syntax.domain.mode
import com.yuanjiasu.syntax.domain.pace
import com.yuanjiasu.syntax.domain.workingSetNumber
import com.yuanjiasu.syntax.domain.workingSets
import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.SetRecord

@Composable
internal fun SetRows(
    model: SyntaxViewModel,
    record: ExerciseRecord,
    draft: ExerciseDraft,
    index: Int,
    previous: List<SetRecord>,
    enabled: Boolean,
    selected: GymSelection?,
    select: (GymSelection?) -> Unit,
    edit: (SetRecord) -> Unit,
    onLogged: () -> Unit,
) {
    val unit = model.settings.unit
    val distanceUnit = model.workout?.distanceUnit(index) ?: DistanceUnit.longDistance(unit)
    val expanded = LocalDensity.current.fontScale >= 1.5f
    var annotating by remember(record.name) { mutableStateOf<SetNoteTarget?>(null) }
    Column {
        if (!expanded && record.sets.isNotEmpty()) TableHeader(draft.mode, unit, distanceUnit, enabled) { model.toggleDistance(index) }
        else if (draft.mode.hasDistance) {
            TextButton(onClick = { model.toggleDistance(index) }, enabled = enabled) { Text(distanceUnit.header) }
        }
        var workingIndex = 0
        record.sets.forEachIndexed { rowIndex, set ->
            key(set.index) {
                val last = if (set.warmup) null else previous.getOrNull(workingIndex++)
                val number = draft.workingSetNumber(record.sets, rowIndex)
                LoggedSetRow(set, number, last, unit, enabled, expanded, draft.mode,
                    { edit(set) }, { model.warmupLogged(index, set) }, { model.deleteLogged(index, set) }) {
                    annotating = SetNoteTarget(number, SetAnnotation.of(set), logged = set)
                }
            }
        }
        DraftRows(model, record, draft, index, previous, distanceUnit, enabled, selected, select, onLogged) { ordinal, row ->
            annotating = SetNoteTarget(ordinal, SetAnnotation.of(row), draft = row.id)
        }
    }
    annotating?.let { target ->
        SetNoteRpeSheet(target.ordinal, target.initial, model.busy, { annotating = null }) { note ->
            val logged = target.logged
            if (logged != null) model.annotateLogged(index, logged, note) { annotating = null }
            else {
                target.draft?.let { id -> model.changeInput(index, id) { it.copy(rpe = note.rpe, note = note.note) } }
                annotating = null
            }
        }
    }
}

/** The set the RPE and note sheet is editing: a logged set, or a draft row by id. */
private data class SetNoteTarget(
    val ordinal: Int, val initial: SetAnnotation, val logged: SetRecord? = null, val draft: String? = null,
)

@Composable
private fun DraftRows(
    model: SyntaxViewModel, record: ExerciseRecord, draft: ExerciseDraft, index: Int, previous: List<SetRecord>,
    distance: DistanceUnit, enabled: Boolean, selected: GymSelection?, select: (GymSelection?) -> Unit, onLogged: () -> Unit,
    annotate: (Int, SetInput) -> Unit,
) {
    val current = draft.lastWorkingSet(record.sets)
    val matching = draft.workingSets(previous)
    var matchingIndex = draft.workingSets(record.sets).size
    val editable = enabled && model.setTimer == null
    draft.rows.forEachIndexed { rowIndex, row ->
        key(row.id) {
            val last = if (row.warmup) null else matching.getOrNull(matchingIndex++) ?: matching.lastOrNull()
            val unit = row.massUnit ?: model.settings.unit
            val input = draft.resolved(row, current, last, unit)
            val focus = selected?.takeIf { it.rowId == row.id }?.keys?.field
            val rowDistance = input.distanceUnit(draft.mode, distance)
            val number = draft.workingSetNumber(record.sets, record.sets.size + rowIndex)
            DraftSetRow(input, draft.mode, unit, rowDistance, number, last, editable,
                focus, { field -> select(GymSelection(draft.id, row.id, GymKeypadState(field))) },
                change = { model.changeInput(index, row.id, it) },
                delete = { model.deleteDraft(index, row.id) },
                log = { model.log(index, row.id) { select(null); onLogged() } },
                annotate = { annotate(number, row) },
                play = if (draft.mode == SetMode.Timed) ({
                    select(null)
                    model.startSetTimer(index, input)
                }) else null)
        }
    }
}

@Composable
private fun TableHeader(
    mode: SetMode, unit: WeightUnit, distance: DistanceUnit, enabled: Boolean, toggle: () -> Unit,
) {
    Row(Modifier.fillMaxWidth().padding(vertical = Space.xs), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
        TableTitle(stringResource(R.string.ui_set_header), 0.63f)
        TableTitle(stringResource(R.string.ui_previous), 1.48f)
        if (mode != SetMode.Cardio) TableTitle(firstLabel(mode, unit, distance).uppercase(), 1f)
        if (mode.hasDistance) {
            Text(distance.header, Modifier.weight(1.35f)
                .clickable(enabled, onClickLabel = "Toggle distance unit", onClick = toggle).padding(vertical = Space.sm),
                color = colors[Tone.Ink1], style = MaterialTheme.typography.labelSmall, textAlign = TextAlign.Center)
        }
        TableTitle(stringResource(if (mode.hasTime) R.string.ui_time_header else R.string.ui_reps_header), 1f)
        TableTitle("✓", 0.68f)
    }
}

@Composable
private fun RowScope.TableTitle(label: String, width: Float) {
    Text(label, Modifier.weight(width), color = colors[Tone.Ink2], style = MaterialTheme.typography.labelSmall,
        textAlign = TextAlign.Center, maxLines = 1)
}

@Composable
private fun DraftSetRow(
    input: SetInput, mode: SetMode, unit: WeightUnit, distance: DistanceUnit, ordinal: Int,
    previous: SetRecord?, enabled: Boolean, focused: GymField?, focus: (GymField) -> Unit,
    change: ((SetInput) -> SetInput) -> Unit, delete: () -> Unit, log: () -> Unit, annotate: () -> Unit,
    play: (() -> Unit)?,
) {
    SwipeDeleteSet(enabled, delete) {
        Column(Modifier.padding(vertical = Space.xs), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                SetBadge(ordinal, input.warmup, enabled, { change { it.copy(warmup = !it.warmup) } }, delete, annotate,
                    Modifier.size(34.dp))
                previous?.let { set ->
                    PreviousSetChip(set, unit, enabled) {
                        val recorded = SetInput.from(set, unit)
                        val value = if (mode.hasDistance) recorded.convertDistance(mode, null, distance) else recorded
                        change { it.copy(first = value.first, second = value.second, distance = value.distance,
                            firstEntered = true, secondEntered = true, distanceUnit = distance.takeIf { mode.hasDistance }) }
                    }
                }
            }
            ActiveSetFields(input, mode, unit, distance, ordinal, enabled, focused, focus, play, log)
            SetAnnotation.of(input).label?.let { Muted(it) }
            if (mode == SetMode.Cardio) readDistance(input.first, distance)?.let {
                pace(it.markdown, input.second)?.let { pace -> Muted(pace) }
            }
        }
        Rule()
    }
}

@Composable
private fun RowScope.SetBadge(
    ordinal: Int, warmup: Boolean, enabled: Boolean, toggle: () -> Unit, delete: () -> Unit, annotate: () -> Unit,
    modifier: Modifier = Modifier.weight(0.63f),
) {
    var open by remember { mutableStateOf(false) }
    Box(modifier, contentAlignment = Alignment.Center) {
        Text(if (warmup) "W" else ordinal.toString(), textAlign = TextAlign.Center,
            style = MaterialTheme.typography.labelMedium, color = colors[if (warmup) Tone.Yellow else Tone.Ink1],
            modifier = Modifier.fillMaxWidth().background(colors[Tone.Surface2], controlShape)
                .clickable(enabled = enabled, onClickLabel = "Set $ordinal options") { open = true }
                .padding(vertical = Space.sm))
        DropdownMenu(open, { open = false }) {
            DropdownMenuItem(text = { Text(if (warmup) stringResource(R.string.ui_working_set) else stringResource(R.string.ui_warmup)) }, enabled = enabled,
                onClick = { open = false; toggle() })
            DropdownMenuItem(text = { Text("RPE & note") }, enabled = enabled, onClick = { open = false; annotate() })
            DropdownMenuItem(text = { Text(stringResource(R.string.ui_delete_set), color = colors[Tone.Red]) }, enabled = enabled,
                onClick = { open = false; delete() })
        }
    }
}

@Composable
private fun LoggedSetRow(
    set: SetRecord, ordinal: Int, previous: SetRecord?, unit: WeightUnit, enabled: Boolean, expanded: Boolean,
    mode: SetMode,
    edit: () -> Unit, warmup: () -> Unit, delete: () -> Unit, annotate: () -> Unit) {
    val editable = enabled && set.mode() != null
    SwipeDeleteSet(editable, delete) {
        val input = SetInput.from(set, unit)
        val annotation = SetAnnotation.of(set).label
        if (expanded) {
            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                SetBadge(ordinal, set.warmup, editable, warmup, delete, annotate)
                Text(set.label(unit), Modifier.weight(2f).padding(horizontal = Space.sm)
                    .clickable(editable, onClickLabel = "Edit set $ordinal", onClick = edit))
                Icon(Icons.Filled.Check, "Set $ordinal logged", Modifier.size(24.dp), tint = colors[Tone.Green])
            }
            previous?.let { Muted("Previous · ${it.label(unit)}") }
        } else {
            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                SetBadge(ordinal, set.warmup, editable, warmup, delete, annotate)
                Text(previous?.label(unit) ?: "—", Modifier.weight(1.48f), color = colors[Tone.Ink2],
                    style = MaterialTheme.typography.labelSmall, textAlign = TextAlign.Center, maxLines = 2)
                Row(Modifier.weight(if (mode.hasDistance) 2.35f + if (mode.hasWeight) 1f else 0f else 2f).clickable(editable, onClickLabel = "Edit set $ordinal", onClick = edit),
                    horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                    if (mode.hasDistance || set.mode()?.hasDistance != false) {
                        Text(set.label(unit), Modifier.weight(1f), textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.bodyMedium)
                    }
                    else {
                        Text(input.first.ifBlank { if (set.mode() == SetMode.Bodyweight) "BW" else "—" },
                            Modifier.weight(1f), textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
                        Text(input.second.ifBlank { "—" }, Modifier.weight(1f), textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.bodyMedium, maxLines = 1)
                    }
                }
                Icon(Icons.Filled.Check, "Set $ordinal logged", Modifier.weight(0.68f).size(17.dp),
                    tint = colors[Tone.Green])
            }
        }
        annotation?.let { Muted(it) }
        Rule()
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SwipeDeleteSet(enabled: Boolean, delete: () -> Unit, content: @Composable () -> Unit) {
    val view = LocalView.current
    val density = LocalDensity.current
    val state = remember(density) {
        SwipeToDismissBoxState(SwipeToDismissBoxValue.Settled, density, positionalThreshold = { it * .4f })
    }
    val dismissal = state.currentValue
    LaunchedEffect(dismissal) {
        if (dismissal == SwipeToDismissBoxValue.EndToStart) {
            if (enabled) delete()
            state.snapTo(SwipeToDismissBoxValue.Settled)
        }
    }
    val pastThreshold = state.targetValue == SwipeToDismissBoxValue.EndToStart
    LaunchedEffect(pastThreshold) {
        if (pastThreshold && enabled) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }
    SwipeToDismissBox(
        state = state,
        modifier = Modifier.clip(controlShape),
        enableDismissFromStartToEnd = false,
        enableDismissFromEndToStart = enabled,
        gesturesEnabled = enabled,
        backgroundContent = {
            Box(Modifier.fillMaxSize().background(colors[Tone.Red]).padding(horizontal = Space.lg),
                contentAlignment = Alignment.CenterEnd) {
                Icon(Icons.Filled.Delete, null, tint = colors[Tone.OnRed])
            }
        },
    ) {
        Column(Modifier.fillMaxWidth().background(colors[Tone.Surface1])) { content() }
    }
}

private fun firstLabel(mode: SetMode, unit: WeightUnit, distance: DistanceUnit) = when (mode) {
    SetMode.Strength, SetMode.LoadedDistance -> unit.label
    SetMode.Bodyweight -> "BW"
    SetMode.Timed -> "—"
    SetMode.Cardio -> distance.header
}
