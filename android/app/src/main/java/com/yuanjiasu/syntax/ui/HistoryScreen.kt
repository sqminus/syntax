package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.res.pluralStringResource
import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.CheckCircle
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
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.FinishedWorkout
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.SetPerformance
import com.yuanjiasu.syntax.domain.HistoryIndex
import com.yuanjiasu.syntax.domain.volumeText
import com.yuanjiasu.syntax.domain.WorkoutReceipt
import com.yuanjiasu.syntax.domain.distanceText
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.clock
import com.yuanjiasu.syntax.domain.humanDate
import com.yuanjiasu.syntax.domain.label
import com.yuanjiasu.syntax.domain.pace
import com.yuanjiasu.syntax.domain.sessionNote
import com.yuanjiasu.syntax.domain.split
import com.yuanjiasu.syntax.domain.quantity
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord

internal enum class HistoryTab(val label: Int) { Workouts(R.string.ui_workouts), Records(R.string.ui_records) }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun HistoryScreen(
    model: SyntaxViewModel, tab: HistoryTab, selectTab: (HistoryTab) -> Unit, progression: (String) -> Unit,
    open: (WorkoutEntry) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    var archive by remember { mutableStateOf<WorkoutEntry?>(null) }
    var saveRoutinePath by rememberSaveable { mutableStateOf<String?>(null) }
    val history = model.vault.snapshot.history
    val today = java.time.LocalDate.now()
    val language = LocalCatalogLanguage.current
    val exercises = model.exercises
    val names = remember(language, exercises) { exercises.associate { it.name to language.name(it) } }
    val workouts = remember(history, query, today, names) {
        val term = query.trim()
        history.workouts.filter { inHistoryWindow(it.date, today) }.filter { entry ->
            entry.title.contains(term, true) || entry.date?.humanDate()?.contains(term, true) == true ||
                entry.document.exercises.any { it.name.contains(term, true) || names[it.name]?.contains(term, true) == true }
        }
    }
    val months = remember(workouts) { historyMonths(workouts) }
    Column {
        PrimaryTabRow(tab.ordinal, containerColor = colors[Tone.Surface0], divider = { Rule() }) {
            HistoryTab.entries.forEach { item ->
                Tab(selected = tab == item, onClick = { selectTab(item) }, text = { Text(stringResource(item.label)) })
            }
        }
        PullToRefreshBox(isRefreshing = model.refreshing, onRefresh = model::refresh, modifier = Modifier.weight(1f)) {
            when (tab) {
                HistoryTab.Workouts -> Column {
                    SearchBox(query, { query = it }, stringResource(R.string.ui_search_workouts), Modifier.padding(Space.lg))
                    LazyColumn(contentPadding = PaddingValues(start = Space.lg, end = Space.lg, bottom = Space.xl),
                        verticalArrangement = Arrangement.spacedBy(Space.md)) {
                        if (workouts.isEmpty()) item {
                            EmptyContent(if (query.isBlank()) stringResource(R.string.ui_no_workouts) else stringResource(R.string.ui_no_matches),
                                if (query.isBlank()) stringResource(R.string.ui_history_hint) else stringResource(R.string.ui_search_hint))
                        }
                        months.forEach { month ->
                            item(key = "month-${month.month}") { HistoryMonthHeader(month, model.settings.unit) }
                            items(month.workouts, key = { it.path }) { entry ->
                                WorkoutCard(entry, model, { open(entry) }, { saveRoutinePath = entry.path }) { archive = entry }
                            }
                        }
                        if (model.vault.snapshot.skipped.isNotEmpty()) item {
                            Muted(stringResource(R.string.settings_skipped, model.vault.snapshot.skipped.size))
                        }
                    }
                }
                HistoryTab.Records -> PersonalRecordsScreen(history, model.settings.unit, names, progression) { path ->
                    history.workouts.firstOrNull { it.path == path }?.let(open)
                }
            }
        }
    }
    archive?.let { entry ->
        ArchiveWorkoutDialog(entry, { archive = null }) { archive = null; model.archive(entry) {} }
    }
    saveRoutinePath?.let { path -> history.workouts.firstOrNull { it.path == path } }?.let { entry ->
        SaveRoutineDialog(entry, model, { saveRoutinePath = null })
    }
}

@Composable
private fun WorkoutCard(
    entry: WorkoutEntry, model: SyntaxViewModel, open: () -> Unit, saveRoutine: () -> Unit, archive: () -> Unit,
) {
    var options by remember { mutableStateOf(false) }
    SyntaxCard(Modifier.clickable(onClick = open)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(entry.title, style = MaterialTheme.typography.titleMedium, maxLines = 2,
                    overflow = TextOverflow.Ellipsis)
                Muted(entry.date?.humanDate() ?: stringResource(R.string.workout_no_date))
            }
            Box {
                IconButton(onClick = { options = true }) { Icon(Icons.Filled.MoreVert, stringResource(R.string.ui_workout_options)) }
                DropdownMenu(options, { options = false }) {
                    DropdownMenuItem(text = { Text(stringResource(R.string.ui_repeat_workout)) }, enabled = !model.busy,
                        onClick = { options = false; model.repeat(entry) })
                    DropdownMenuItem(text = { Text(stringResource(R.string.ui_save_routine)) },
                        enabled = entry.document.exercises.isNotEmpty() && !model.busy,
                        onClick = { options = false; saveRoutine() })
                    DropdownMenuItem(text = { Text(stringResource(R.string.workout_archive)) }, enabled = !model.busy,
                        onClick = { options = false; archive() })
                }
            }
        }
        ThumbStrip(entry.document.exercises.map { it.name }, model::exercise)
        val metrics = entry.stats
        val count = entry.document.exercises.size
        val facts = listOf(
            if (count == 1) stringResource(R.string.ui_one_exercise) else stringResource(R.string.ui_exercise_count, count),
            pluralStringResource(R.plurals.workout_sets, metrics.sets, metrics.sets),
        )
        val volume = metrics.volumeKg.takeIf { it > 0 }?.let { volumeText(it, model.settings.unit) }
        Muted((facts + listOfNotNull(volume)).joinToString(" · "))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun WorkoutDetailScreen(entry: WorkoutEntry, model: SyntaxViewModel, exit: () -> Unit) {
    val canEdit = entry.document.editability == EditabilityView.EDITABLE
    var editing by rememberSaveable(entry.path) { mutableStateOf(false) }
    var exerciseHistory by rememberSaveable(entry.path) { mutableStateOf<String?>(null) }
    if (editing && canEdit) {
        HistoryEditWorkoutScreen(entry, model) { editing = false }
        return
    }
    PageHeader(entry.title, back = exit) {
        WorkoutDetailMenu(entry, model, canEdit, { editing = true }, exit)
    }
    WorkoutDetailContent(entry, model, onExercise = { exerciseHistory = it })
    exerciseHistory?.let { name ->
        val history = model.vault.snapshot.history.exercise(name).filter { it.sets.isNotEmpty() }.take(20)
        ModalBottomSheet(onDismissRequest = { exerciseHistory = null },
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = colors[Tone.Surface0]) {
            LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
                item { Text(model.historyLabel(name), Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge) }
                item { SectionLabel(stringResource(R.string.exercise_history)) }
                exerciseHistoryItems(history, model.settings.unit)
            }
        }
    }
}

@Composable
private fun WorkoutDetailMenu(
    entry: WorkoutEntry, model: SyntaxViewModel, canEdit: Boolean, edit: () -> Unit, exit: () -> Unit,
) {
    val context = LocalContext.current
    var saveRoutine by rememberSaveable(entry.path) { mutableStateOf(false) }
    var archive by rememberSaveable(entry.path) { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val history = model.vault.snapshot.history.workouts
    val unit = model.settings.unit
    val share = rememberShareWorkout(model::onError) {
        val prior = history.dropWhile { it.path != entry.path }.drop(1)
        WorkoutReceipt.from(entry, HistoryIndex(prior).newRecords(entry), unit)
    }
    Box {
        IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, stringResource(R.string.ui_workout_actions)) }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(text = { Text(stringResource(R.string.workout_edit)) }, enabled = canEdit && !model.busy,
                onClick = { menu = false; edit() })
            DropdownMenuItem(text = { Text(stringResource(R.string.ui_repeat_workout)) }, enabled = !model.busy,
                onClick = { menu = false; model.repeat(entry) })
            DropdownMenuItem(text = { Text(stringResource(R.string.ui_save_routine)) }, enabled = entry.document.exercises.isNotEmpty() && !model.busy,
                onClick = { menu = false; saveRoutine = true })
            DropdownMenuItem(text = { Text(stringResource(R.string.workout_share)) }, onClick = { menu = false; share() })
            DropdownMenuItem(text = { Text(stringResource(R.string.workout_share_md)) }, onClick = {
                menu = false
                val intent = Intent(Intent.ACTION_SEND).setType("text/markdown")
                    .putExtra(Intent.EXTRA_TEXT, entry.document.formatted)
                context.startActivity(Intent.createChooser(intent, null))
            })
            DropdownMenuItem(text = { Text(stringResource(R.string.workout_archive)) }, enabled = !model.busy,
                onClick = { menu = false; archive = true })
        }
    }
    if (archive) ArchiveWorkoutDialog(entry, { archive = false }) {
        archive = false
        model.archive(entry, exit)
    }
    if (saveRoutine) SaveRoutineDialog(entry, model, { saveRoutine = false })
}

@Composable
private fun WorkoutDetailContent(entry: WorkoutEntry, model: SyntaxViewModel, onExercise: (String) -> Unit) {
    val unit = model.settings.unit
    LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(Space.md)) {
                Muted(entry.date?.humanDate() ?: stringResource(R.string.workout_no_date))
                StatStrip(stats(entry, unit))
                PrimaryButton(stringResource(R.string.ui_repeat_workout), { model.repeat(entry) }, Modifier.fillMaxWidth(), !model.busy) {
                    Icon(Icons.Filled.PlayArrow, null, Modifier.size(18.dp))
                }
                if (entry.document.editability == EditabilityView.READ_ONLY) {
                    Muted(stringResource(R.string.workout_legacy))
                } else if (entry.document.diagnostics.isNotEmpty()) {
                    Muted(stringResource(R.string.workout_legacy_saved))
                }
            }
        }
        entry.document.sessionNote?.let { note -> item { SyntaxCard { Text(note) } } }
        items(entry.document.exercises, key = { it.index.toInt() }) { exercise ->
            SyntaxCard {
                HistoryExerciseHeading(exercise.name, model) { onExercise(exercise.name) }
                exercise.sets.forEach { set -> WorkoutDetailSet(set, unit) }
            }
        }
    }
}

@Composable
internal fun SyntaxViewModel.historyLabel(raw: String): String {
    val match = exercise(raw)
    return if (match.name == raw) LocalCatalogLanguage.current.name(match) else raw
}

@Composable
private fun HistoryExerciseHeading(name: String, model: SyntaxViewModel, open: () -> Unit) {
    Row(Modifier.clickable(onClickLabel = stringResource(R.string.workout_show_recent), onClick = open).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Space.md),
        verticalAlignment = Alignment.CenterVertically) {
        Thumb(model.exercise(name), Modifier.size(42.dp))
        Text(model.historyLabel(name), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null)
    }
}

@Composable
private fun WorkoutDetailSet(set: SetRecord, unit: WeightUnit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Text((if (set.warmup) "W · " else "") + set.label(unit))
            (set.body as? SetBodyView.Cardio)?.let { cardio ->
                cardio.split?.let { pace(cardio.distance, it) }?.let { Muted("Pace $it") }
            }
            set.rpe?.let { Muted("RPE ${quantity(it)}") }
            set.note?.let { Muted(it) }
        }
    }
}

@Composable
internal fun WorkoutSummaryScreen(summary: FinishedWorkout, model: SyntaxViewModel) {
    val entry = summary.entry
    val unit = model.settings.unit
    val share = rememberShareWorkout(model::onError) { WorkoutReceipt.from(entry, summary.records, unit) }
    var name by rememberSaveable(entry.path) { mutableStateOf(false) }
    var saved by rememberSaveable(entry.path) { mutableStateOf(false) }
    Column {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(Space.lg),
            verticalArrangement = Arrangement.spacedBy(Space.lg)) {
            item { SavedWorkoutHeading(entry.title) }
            item {
                val metrics = stats(entry, unit)
                val rowSize = if (LocalDensity.current.fontScale >= 1.5f) 1 else 3
                Column(verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                    metrics.chunked(rowSize).forEach { StatStrip(it) }
                }
            }
            if (summary.records.isNotEmpty()) item { SummaryRecords(summary, unit, model) }
            items(entry.document.exercises, key = { it.index.toInt() }) { exercise ->
                SyntaxCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(Space.md), verticalAlignment = Alignment.CenterVertically) {
                        Thumb(model.exercise(exercise.name), Modifier.size(42.dp))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                            Text(model.historyLabel(exercise.name), style = MaterialTheme.typography.titleMedium)
                            Muted(groupedSets(exercise.sets.map {
                                val label = it.label(unit)
                                if (it.warmup) "Warm-up · $label" else label
                            }))
                        }
                    }
                }
            }
            item { SecondaryButton(stringResource(R.string.workout_share), share, Modifier.fillMaxWidth()) }
            item {
                SecondaryButton(if (saved) stringResource(R.string.ui_routine_saved) else stringResource(R.string.ui_save_routine), { name = true },
                    Modifier.fillMaxWidth(), !saved && !model.busy)
            }
        }
        Rule()
        PrimaryButton(stringResource(R.string.ui_done), model::closeSummary, Modifier.fillMaxWidth().padding(Space.lg))
    }
    if (name) SaveRoutineDialog(entry, model, { name = false }) { saved = true }
}

@Composable
private fun SummaryRecords(summary: FinishedWorkout, unit: WeightUnit, model: SyntaxViewModel) {
    SyntaxCard {
        SectionLabel(stringResource(R.string.exercise_records))
        summary.records.forEach { record ->
            val performance = record.performance
            val label = performance.title.takeUnless { performance is SetPerformance.Strength }
            Text(listOfNotNull(model.historyLabel(record.exercise), label, performance.display(unit)).joinToString(" · "),
                color = colors[Tone.Green])
        }
    }
}

@Composable
private fun SavedWorkoutHeading(title: String) {
    Column(verticalArrangement = Arrangement.spacedBy(Space.sm)) {
        Icon(Icons.Filled.CheckCircle, null, Modifier.size(32.dp), tint = colors[Tone.Green])
        Text(stringResource(R.string.ui_saved), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineLarge)
        if (title.isNotBlank() && title != "Workout") Muted(title)
    }
}

private fun groupedSets(labels: List<String>): String {
    val runs = mutableListOf<Pair<String, Int>>()
    for (label in labels) {
        val last = runs.lastOrNull()
        if (last?.first == label) runs[runs.lastIndex] = label to (last.second + 1)
        else runs.add(label to 1)
    }
    return runs.joinToString("\n") { (label, count) ->
        if (count == 1) label else "$count sets · $label"
    }
}

@Composable
private fun ArchiveWorkoutDialog(entry: WorkoutEntry, dismiss: () -> Unit, action: () -> Unit) {
    Confirm(stringResource(R.string.workout_archive_title), stringResource(R.string.workout_archive_help, entry.title),
        stringResource(R.string.workout_archive_action), dismiss, action, destructive = true)
}

@Composable
private fun stats(entry: WorkoutEntry, unit: WeightUnit): List<Pair<String, String>> = buildList {
    entry.duration?.let { add(stringResource(R.string.workout_duration) to clock(it.toLong())) }
    add(stringResource(R.string.workout_set_count) to entry.stats.sets.toString())
    if (entry.stats.volumeKg > 0) add(stringResource(R.string.workout_volume) to volumeText(entry.stats.volumeKg, unit))
    if (entry.stats.distanceM > 0) add(stringResource(R.string.ui_distance) to distanceText(entry.stats.distanceM, unit))
    if (size < 2 && entry.stats.reps > 0) add(stringResource(R.string.ui_reps) to entry.stats.reps.toString())
}
