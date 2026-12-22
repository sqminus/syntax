package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.sessionNote
import com.yuanjiasu.syntax.domain.mode
import com.yuanjiasu.syntax.domain.clock
import com.yuanjiasu.syntax.domain.SetTimerState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ActiveWorkoutScreen(model: SyntaxViewModel, workout: ActiveWorkout, onLogged: () -> Unit) {
    var picker by rememberSaveable(workout.id, stateSaver = ExercisePicker.Saver) {
        mutableStateOf<ExercisePicker?>(null)
    }
    var guideName by rememberSaveable(workout.id) { mutableStateOf<String?>(null) }
    var removalId by rememberSaveable(workout.id) { mutableStateOf<String?>(null) }
    var replaceId by rememberSaveable(workout.id) { mutableStateOf<String?>(null) }
    var editing by remember(workout.id) { mutableStateOf<LoggedSetEdit?>(null) }
    var menu by remember { mutableStateOf(false) }
    var prompt by rememberSaveable(workout.id) { mutableStateOf("") }
    var arranging by rememberSaveable(workout.id) { mutableStateOf(false) }
    var supersetAnchor by rememberSaveable(workout.id) { mutableStateOf<String?>(null) }
    var undoOrder by rememberSaveable(workout.id) { mutableStateOf<ArrayList<String>?>(null) }
    var gymSelection by remember(workout.id) { mutableStateOf<GymSelection?>(null) }
    val selectedRow = gymSelection?.let { selection ->
        selection.resolve(workout, model)?.let { selection to it }
    }
    var lastKeypadRow by remember(workout.id) { mutableStateOf<Pair<GymSelection, GymRow>?>(null) }
    SideEffect { if (selectedRow != null) lastKeypadRow = selectedRow }
    val setTimer = model.setTimer
    val keypadVisible = selectedRow != null && setTimer == null
    val ordered = workout.orderedExerciseIds
    val note = workout.document.sessionNote
    val exerciseOffset = if (note == null) 0 else 1
    val indexOf = workout.exercises.mapIndexed { index, draft -> draft.id to index }.toMap()
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    fun selectKeypad(value: GymSelection?) {
        if (value != null) {
            focus.clearFocus()
            keyboard?.hide()
        }
        gymSelection = value
    }
    BackHandler(keypadVisible) { selectKeypad(null) }
    LaunchedEffect(keypadVisible) {
        if (!keypadVisible) gymSelection = null
    }
    LaunchedEffect(undoOrder) {
        if (undoOrder != null) {
            delay(5_000)
            undoOrder = null
        }
    }
    fun select(id: String) {
        selectKeypad(null)
        focus.clearFocus()
        keyboard?.hide()
        model.focusExercise(id)
        val destination = ordered.indexOf(id)
        if (destination >= 0 && workout.layout.focused == id) scope.launch { list.animateScrollToItem(destination + exerciseOffset) }
    }
    LaunchedEffect(workout.layout.focused) {
        val id = workout.layout.focused ?: return@LaunchedEffect
        val destination = ordered.indexOf(id)
        if (destination >= 0) list.animateScrollToItem(destination + exerciseOffset)
    }
    val resumedFinish = workout.finishAt != null
    val hasPendingSets = workout.exercises.any { it.rows.isNotEmpty() }
    fun ask(next: String) {
        selectKeypad(null)
        prompt = next
    }
    fun finish() {
        if (resumedFinish || hasPendingSets) ask("finish") else model.finish()
    }

    val canClose = !workout.canFinish && setTimer == null
    Column {
        Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(end = Space.xs),
            verticalAlignment = Alignment.CenterVertically) {
            IconButton(model::closeActive, enabled = !model.busy) {
                Icon(if (canClose) Icons.Filled.Close else Icons.Filled.KeyboardArrowDown,
                    stringResource(if (canClose) R.string.workout_close else R.string.workout_minimize))
            }
            Column(Modifier.weight(1f).clickable(enabled = !resumedFinish) { ask("title") }
                .padding(vertical = Space.xs)) {
                Text(workout.title, style = MaterialTheme.typography.titleMedium, maxLines = 1,
                    overflow = TextOverflow.Ellipsis)
                Text(workoutElapsed(workout), style = MaterialTheme.typography.labelMedium, color = colors[Tone.Ink2])
            }
            if (!canClose) PrimaryButton(if (resumedFinish) stringResource(R.string.ui_retry_finish) else stringResource(R.string.ui_finish), ::finish, enabled = !model.busy)
            androidx.compose.foundation.layout.Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, stringResource(R.string.ui_workout_options)) }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem(text = { Text(stringResource(if (canClose) R.string.workout_close else R.string.workout_minimize)) },
                        enabled = !model.busy, onClick = { menu = false; model.closeActive() })
                    if (!resumedFinish) {
                        DropdownMenuItem(text = { Text(stringResource(R.string.ui_edit_title)) }, onClick = { menu = false; ask("title") })
                        DropdownMenuItem(text = { Text(if (note == null) stringResource(R.string.ui_add_session_note) else stringResource(R.string.ui_edit_session_note)) },
                            enabled = !model.busy, onClick = { menu = false; ask("note") })
                        DropdownMenuItem(text = { Text(stringResource(R.string.ui_discard_workout), color = colors[Tone.Red]) },
                            enabled = !model.busy, onClick = {
                                menu = false
                                if (canClose) model.discard() else ask("discard")
                            })
                    }
                }
            }
        }
        Rule()
        if (resumedFinish) {
            SyntaxCard(Modifier.padding(Space.lg)) {
                Text(stringResource(R.string.ui_finish_interrupted), style = MaterialTheme.typography.titleMedium)
                Muted(stringResource(R.string.workout_retry_help))
                if (workout.nextDigest != null) TextButton(onClick = { ask("keep") }, enabled = !model.busy) {
                    Text(stringResource(R.string.workout_keep_close))
                }
            }
        }
        if (!resumedFinish && !keypadVisible && ordered.size > 1) {
            WorkoutActions(!model.busy, { selectKeypad(null); arranging = true },
                { selectKeypad(null); supersetAnchor = "" })
        }
        if (!keypadVisible) workout.layout.next?.let { id ->
            indexOf[id]?.takeIf { index -> workout.exercises[index].rows.any { !it.warmup } }?.let { index ->
                TextButton(onClick = { select(id) }, enabled = !model.busy) {
                    val next = model.exercise(workout.document.exercises[index].name)
                    Text(stringResource(R.string.workout_next, LocalCatalogLanguage.current.name(next)))
                }
            }
        }
        LazyColumn(Modifier.weight(1f), state = list,
            contentPadding = PaddingValues(start = Space.lg, end = Space.lg, top = Space.md, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.md)) {
            note?.let { item { SyntaxCard { Text(it) } } }
            if (workout.exercises.isEmpty()) item {
                EmptyContent(stringResource(R.string.ui_no_exercises_yet), stringResource(R.string.ui_begin_sets))
            }
            items(ordered, key = { it }) { id ->
                val index = indexOf.getValue(id)
                val draft = workout.exercises[index]
                val record = workout.document.exercises[index]
                val exercise = model.exercise(record.name)
                val group = workout.layout.groupOf(id)
                ExerciseSetCard(model, exercise, record, draft, index,
                    enabled = !resumedFinish, onLogged = onLogged, modifier = Modifier.animateItem(),
                    replace = {
                        selectKeypad(null)
                        if (record.sets.isEmpty()) picker = ExercisePicker.Replace(id) else replaceId = id
                    },
                    remove = {
                        selectKeypad(null)
                        if (record.sets.isEmpty()) { if (!model.busy) model.remove(index) } else removalId = id
                    },
                    guide = { selectKeypad(null); guideName = record.name }, selected = gymSelection, select = ::selectKeypad,
                    editLogged = { editing = LoggedSetEdit(id, it) },
                    collapsed = id in workout.layout.collapsed, toggleCollapsed = { model.toggleExerciseCollapsed(id) },
                    focus = { select(id) }, supersetLabel = workout.layout.position(id),
                    editSuperset = if (ordered.size > 1) ({ selectKeypad(null); supersetAnchor = id }) else null,
                    unlinkSuperset = group?.let {
                        { model.configureSuperset(it.members, it.members - id, workout.layout.autoAdvance) }
                    })
            }
            if (!resumedFinish) item {
                if (workout.canFinish && !hasPendingSets) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Muted(stringResource(R.string.workout_all_logged), Modifier.weight(1f))
                        TextButton(onClick = ::finish, enabled = !model.busy) { Text(stringResource(R.string.ui_save_finish)) }
                    }
                }
                PrimaryButton(stringResource(R.string.ui_add_exercise), { selectKeypad(null); picker = ExercisePicker.Add }, Modifier.fillMaxWidth(), !model.busy) {
                    Icon(Icons.Filled.Add, null, Modifier.size(18.dp))
                }
            }
        }
        if (!resumedFinish && !keypadVisible) undoOrder?.let { previous ->
            Surface(
                Modifier.align(Alignment.CenterHorizontally).padding(bottom = Space.sm),
                shape = CircleShape, color = colors[Tone.Surface2],
            ) {
                TextButton(onClick = {
                    model.arrangeExercises(previous) { undoOrder = null }
                }, enabled = !model.busy) { Text(stringResource(R.string.ui_undo_order)) }
            }
        }
        if (setTimer != null) SetTimerDock(setTimer, model, onLogged)
        RestTimerBar(compact = keypadVisible, hidden = setTimer != null)
        AnimatedVisibility(
            visible = keypadVisible,
            enter = slideInVertically { it / 3 } + fadeIn(),
            exit = slideOutVertically { it / 3 } + fadeOut(),
        ) {
            (selectedRow ?: lastKeypadRow)?.let { (selection, row) ->
                ActiveGymKeypad(selection, row, model, ::selectKeypad, onLogged, enabled = keypadVisible)
            }
        }
    }
    if (arranging || supersetAnchor != null) {
        val rows = ordered.map { id ->
            val index = indexOf.getValue(id)
            val record = workout.document.exercises[index]
            OrganizableExercise(id, model.historyLabel(record.name), stringResource(R.string.workout_progress,
                record.sets.size, record.sets.size + workout.exercises[index].rows.size))
        }
        if (arranging) ArrangeExercisesSheet(rows, model.busy, { arranging = false }) { order ->
            model.arrangeExercises(order) { previous ->
                if (order != previous) undoOrder = ArrayList(previous)
                arranging = false
            }
        }
        supersetAnchor?.let { anchor ->
            val previous = workout.layout.groupOf(anchor)?.members.orEmpty()
            val selected = previous.ifEmpty { listOf(anchor).filter(indexOf::containsKey) }
            val unavailable = workout.layout.supersets.filterNot { it.members == previous }.flatMap { it.members }.toSet()
            SupersetDialog(rows, selected, previous.isNotEmpty(), unavailable, workout.layout.autoAdvance, model.busy,
                { supersetAnchor = null }) { members, advance ->
                model.configureSuperset(previous, members, advance)
                supersetAnchor = null
            }
        }
    }
    picker?.let { open ->
        AddExerciseSheet(model.exercises, open is ExercisePicker.Replace, { picker = null }) { picked ->
            // A second tap can land before the sheet leaves; only the first one counts.
            val target = picker ?: return@AddExerciseSheet
            picker = null
            when (target) {
                ExercisePicker.Add -> model.append(picked)
                is ExercisePicker.Replace -> indexOf[target.exerciseId]?.let { model.replace(it, picked.single()) }
            }
        }
    }
    guideName?.let { name -> ExerciseGuideSheet(model.exercise(name)) { guideName = null } }
    replaceId?.let(indexOf::get)?.let { index ->
        val record = workout.document.exercises[index]
        Confirm(stringResource(R.string.workout_replace, model.historyLabel(record.name)), loggedSetsRemoved(record.sets.size), stringResource(R.string.ui_replace),
            { replaceId = null }, {
                picker = replaceId?.let(ExercisePicker::Replace)
                replaceId = null
            }, destructive = true)
    }
    removalId?.let(indexOf::get)?.let { index ->
        Confirm(stringResource(R.string.ui_confirm_remove_exercise), stringResource(R.string.workout_remove_help), stringResource(R.string.ui_remove),
            { removalId = null }, {
                if (!model.busy) {
                    removalId = null
                    model.remove(index)
                }
            }, destructive = true, busy = model.busy)
    }
    editing?.let { edit ->
        val index = indexOf[edit.exerciseId]
        if (index != null && edit.set.mode() != null) {
            EditLoggedSet(edit.set, model.settings.unit, { editing = null }, saving = model.busy) {
                model.editLogged(index, edit.set, it) { editing = null }
            }
        }
    }
    when (prompt) {
        "title" -> TextEntryDialog(stringResource(R.string.ui_workout_title), stringResource(R.string.ui_title), workout.title, { prompt = "" }, saving = model.busy) {
            prompt = ""; model.rename(it)
        }
        "finish" -> Confirm(stringResource(R.string.ui_confirm_finish),
            if (hasPendingSets && !resumedFinish) stringResource(R.string.ui_save_pending)
            else stringResource(R.string.ui_save_logged),
            stringResource(R.string.ui_finish), { prompt = "" }, { prompt = ""; model.finish() })
        "discard" -> Confirm(stringResource(R.string.ui_confirm_discard), stringResource(R.string.ui_discard_message),
            stringResource(R.string.ui_discard), { prompt = "" }, { prompt = ""; model.discard() }, destructive = true)
        "note" -> SessionNoteSheet(note, model.busy, { prompt = "" }) { model.sessionNote(it) { prompt = "" } }
        "keep" -> Confirm(stringResource(R.string.ui_keep_up_next), stringResource(R.string.workout_keep_help),
            stringResource(R.string.ui_keep_plan), { prompt = "" }, { prompt = ""; model.finish(keepPlan = true) })
    }
}

@Composable
private fun WorkoutActions(enabled: Boolean, arrange: () -> Unit, group: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = Space.md), horizontalArrangement = Arrangement.End) {
        TextButton(onClick = arrange, enabled = enabled) { Text(stringResource(R.string.ui_arrange)) }
        TextButton(onClick = group, enabled = enabled) { Text(stringResource(R.string.ui_create_superset)) }
    }
}

@Composable
internal fun workoutElapsed(workout: ActiveWorkout): String {
    val start = workout.startedAt ?: return clock(0)
    var time by remember(start) { mutableStateOf(Instant.now()) }
    LaunchedEffect(start, workout.finishAt) {
        if (workout.finishAt == null) {
            while (true) {
                time = Instant.now()
                delay(1000)
            }
        }
    }
    return clock(workout.elapsedSeconds(time))
}

@Composable
internal fun ActiveMiniBar(workout: ActiveWorkout, timer: SetTimerState?, resume: () -> Unit) {
    Surface(Modifier.fillMaxWidth().padding(horizontal = Space.lg, vertical = Space.xs).clickable(onClick = resume),
        color = colors[Tone.Accent], contentColor = colors[Tone.OnAccent], shape = controlShape,
        shadowElevation = 5.dp) {
        Row(Modifier.heightIn(min = 48.dp).padding(horizontal = Space.md),
            horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
            Text(timer?.set?.exerciseName ?: workout.title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(if (timer == null) workoutElapsed(workout) else timer.display(setTimerNow(timer)),
                style = MaterialTheme.typography.labelLarge)
            Text(stringResource(R.string.ui_resume), style = MaterialTheme.typography.labelLarge)
        }
    }
}

@Composable
internal fun TextEntryDialog(
    title: String,
    label: String,
    initial: String,
    dismiss: () -> Unit,
    saving: Boolean = false,
    error: String? = null,
    save: (String) -> Unit,
) {
    var text by rememberSaveable(initial) { mutableStateOf(initial) }
    val focus = remember { FocusRequester() }
    val canSave = text.isNotBlank() && !saving
    fun commit() = save(text.trim())
    AlertDialog(onDismissRequest = { if (!saving) dismiss() }, title = { Text(title) },
        text = {
            LaunchedEffect(Unit) { focus.requestFocus() }
            OutlinedTextField(text, { text = it }, Modifier.focusRequester(focus), label = { Text(label) }, singleLine = true,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { if (canSave) commit() }),
                supportingText = error?.let { { Text(it) } }, isError = error != null, enabled = !saving)
        },
        confirmButton = { TextButton(onClick = ::commit, enabled = canSave) { Text(stringResource(R.string.ui_save)) } },
        dismissButton = { TextButton(onClick = dismiss, enabled = !saving) { Text(stringResource(R.string.ui_cancel)) } })
}
