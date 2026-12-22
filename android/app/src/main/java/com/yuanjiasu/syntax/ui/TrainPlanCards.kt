package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.SetPrescription
import com.yuanjiasu.syntax.domain.counted
import com.yuanjiasu.syntax.domain.defaultDraftSets
import com.yuanjiasu.syntax.domain.scheduledLabel
import com.yuanjiasu.syntax.vault.PlanEntry
import java.time.LocalDate

private enum class PlanAction { Preview, Delete, Save, Clear }

@Composable
internal fun RoutineCard(entry: PlanEntry, model: SyntaxViewModel, enabled: Boolean) {
    var action by rememberSaveable(entry.digest, model.vaultId) { mutableStateOf<PlanAction?>(null) }
    SyntaxCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).clickable(onClickLabel = "Preview routine") { action = PlanAction.Preview },
                verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                Text(entry.title, style = MaterialTheme.typography.titleMedium,
                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                Muted(counted(entry.plan.exercises.size, "exercise"))
                ThumbStrip(entry.plan.exercises.map { it.name }, model::exercise)
            }
            TextButton(onClick = { model.start(entry) }, enabled = enabled) { Text(stringResource(R.string.ui_start)) }
            PlanMenu("Routine actions", enabled, "Preview", "Delete routine",
                { action = PlanAction.Preview }, { action = PlanAction.Delete })
        }
    }
    when (action) {
        PlanAction.Preview -> RoutinePreview(entry, model, enabled, { action = null }) {
            action = null
            model.start(entry)
        }
        PlanAction.Delete -> Confirm("Delete routine?", "“${entry.title}” will be removed from Routines.",
            stringResource(R.string.ui_delete), { action = null }, { action = null; model.removePlan(entry) }, destructive = true, busy = model.busy)
        else -> Unit
    }
}

@Composable
internal fun UpNextPlanCard(entry: PlanEntry, model: SyntaxViewModel, enabled: Boolean) {
    var action by rememberSaveable(entry.digest, model.vaultId) { mutableStateOf<PlanAction?>(null) }
    SyntaxCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            SectionLabel(stringResource(R.string.ui_up_next), Modifier.weight(1f))
            // Clear removes next.md; a schedule.md day is edited outside the app.
            PlanMenu("Up Next actions", enabled, stringResource(R.string.ui_save_routine),
                "Clear Up Next".takeIf { entry.scheduleDate == null },
                { action = PlanAction.Save }, { action = PlanAction.Clear })
        }
        Text(entry.title, style = MaterialTheme.typography.headlineSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
        entry.goalTitle?.let { GoalBadge(it) }
        entry.plan.scheduled?.let { Muted(scheduledLabel(it, LocalDate.now())) }
        entry.plan.note?.let { Muted(it) }
        ThumbStrip(entry.plan.exercises.map { it.name }, model::exercise)
        Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            entry.plan.exercises.take(5).forEach { (name, target) ->
                Row(horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                    Text(name, Modifier.weight(1f))
                    target?.let { Muted(it, Modifier.weight(1f, fill = false)) }
                }
            }
            if (entry.plan.exercises.size > 5) Muted("+${entry.plan.exercises.size - 5} more")
        }
        PrimaryButton(stringResource(R.string.ui_start), { model.start(entry) }, Modifier.fillMaxWidth(), enabled) {
            Icon(Icons.Filled.PlayArrow, null, Modifier.size(18.dp))
        }
    }
    when (action) {
        PlanAction.Save -> SaveRoutineDialog(entry, model, { action = null })
        PlanAction.Clear -> Confirm("Clear Up Next?", "This removes next.md from Up Next.",
            "Clear plan", { action = null }, { action = null; model.removePlan(entry) },
            destructive = true, busy = model.busy)
        else -> Unit
    }
}

@Composable
private fun PlanMenu(
    description: String, enabled: Boolean, primary: String, destructive: String?,
    onPrimary: () -> Unit, onDestructive: () -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { expanded = true }, enabled = enabled) {
            Icon(Icons.Filled.MoreVert, description)
        }
        DropdownMenu(expanded, { expanded = false }) {
            DropdownMenuItem(text = { Text(primary) }, onClick = { expanded = false; onPrimary() })
            if (destructive != null) {
                DropdownMenuItem(text = { Text(destructive, color = colors[Tone.Red]) },
                    onClick = { expanded = false; onDestructive() })
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RoutinePreview(
    entry: PlanEntry, model: SyntaxViewModel, enabled: Boolean, dismiss: () -> Unit, start: () -> Unit,
) {
    ModalBottomSheet(onDismissRequest = dismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = colors[Tone.Surface0]) {
        LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
            item {
                Text(entry.title, style = MaterialTheme.typography.headlineSmall)
                Muted(counted(entry.plan.exercises.size, "exercise"))
            }
            items(entry.plan.exercises) { (name, target) ->
                val exercise = model.exercise(name)
                val sets = target?.let(SetPrescription::parse)?.count ?: exercise.mode.defaultDraftSets
                Row(horizontalArrangement = Arrangement.spacedBy(Space.md), verticalAlignment = Alignment.CenterVertically) {
                    Thumb(exercise, Modifier.size(42.dp))
                    Column(Modifier.weight(1f)) {
                        Text(name, style = MaterialTheme.typography.titleMedium)
                        Muted(target ?: counted(sets, "set"))
                    }
                }
                Rule()
            }
            item { PrimaryButton(stringResource(R.string.ui_start_workout), start, Modifier.fillMaxWidth(), enabled) }
        }
    }
}
