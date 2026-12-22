package com.yuanjiasu.syntax.ui

import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import kotlinx.coroutines.delay

internal data class OrganizableExercise(val id: String, val name: String, val progress: String)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ArrangeExercisesSheet(
    exercises: List<OrganizableExercise>,
    busy: Boolean,
    dismiss: () -> Unit,
    error: String? = null,
    save: (List<String>) -> Unit,
) {
    var order by rememberSaveable { mutableStateOf(ArrayList(exercises.map { it.id })) }
    val list = rememberLazyListState()
    val view = LocalView.current
    val drag = remember { ExerciseDrag() }
    val originalOrder = exercises.map { it.id }
    fun move(source: Int, destination: Int) {
        order = ArrayList(order).apply { add(destination, removeAt(source)) }
    }
    val swap by rememberUpdatedState<() -> Unit> {
        drag.crossedSlot(list, order)?.let { (source, destination) ->
            // Keep the viewport anchored to its slot when its first key is the row being dragged.
            list.requestScrollToItem(list.firstVisibleItemIndex, list.firstVisibleItemScrollOffset)
            move(source, destination)
            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        }
    }
    LaunchedEffect(drag.id) {
        while (drag.id != null) {
            val distance = drag.edgeScroll(list)
            if (distance != 0f) list.scrollBy(distance)
            swap()
            delay(16)
        }
    }
    LaunchedEffect(drag.drop) {
        val drop = drag.drop ?: return@LaunchedEffect
        drop.remaining.animateTo(0f)
        drag.drop = null
    }
    val saving by rememberUpdatedState(busy)
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true,
        confirmValueChange = { !saving || it != SheetValue.Hidden })
    val byId = exercises.associateBy { it.id }
    ModalBottomSheet(onDismissRequest = { if (!busy) dismiss() }, sheetState = sheet,
        containerColor = colors[Tone.Surface0],
        properties = ModalBottomSheetProperties(shouldDismissOnBackPress = !busy)) {
        Column(Modifier.padding(horizontal = Space.lg).padding(bottom = Space.lg)) {
            ArrangementHeader(busy || drag.id != null, dismiss) {
                if (order == originalOrder) dismiss() else save(order.toList())
            }
            if (error != null) Text(error, color = colors[Tone.Red])
            LazyColumn(
                Modifier.heightIn(max = (LocalConfiguration.current.screenHeightDp * .55f).dp),
                state = list, verticalArrangement = Arrangement.spacedBy(Space.xs),
            ) {
                itemsIndexed(order, key = { _, id -> id }) { index, id ->
                    byId[id]?.let { exercise ->
                        val lifted = drag.id == id
                        val dropping = drag.drop?.id == id
                        val position = if (lifted || dropping) Modifier.zIndex(1f) else Modifier.animateItem()
                        ArrangeExerciseRow(exercise, busy, index > 0, index < order.lastIndex,
                            lifted, position, Modifier.dragGrip(id, busy, list, drag, swap), { drag.offset(id, list) }) { delta ->
                            if (drag.id == null) {
                                val from = order.indexOf(id)
                                if (from >= 0 && from + delta in order.indices) move(from, from + delta)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Modifier.dragGrip(
    id: String, busy: Boolean, list: LazyListState, drag: ExerciseDrag, swap: () -> Unit,
): Modifier {
    val haptic = LocalHapticFeedback.current
    val view = LocalView.current
    val onCrossSlot by rememberUpdatedState(swap)
    return pointerInput(id, busy) {
        if (busy) return@pointerInput
        detectDragGestures(
            onDragStart = {
                if (drag.start(id, list)) haptic.performHapticFeedback(HapticFeedbackType.LongPress)
            },
            onDrag = { change, delta ->
                if (drag.id == id) {
                    change.consume()
                    drag.top += delta.y
                    onCrossSlot()
                }
            },
            onDragEnd = {
                if (drag.end(id)) view.performHapticFeedback(
                    if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.GESTURE_END
                    else HapticFeedbackConstants.VIRTUAL_KEY,
                )
            },
            onDragCancel = { drag.end(id) },
        )
    }
}

@Composable
private fun ArrangementHeader(busy: Boolean, dismiss: () -> Unit, save: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("Arrange exercises", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        TextButton(onClick = dismiss, enabled = !busy) { Text("Cancel") }
        TextButton(onClick = save, enabled = !busy) { Text("Done") }
    }
}

@Composable
private fun ArrangeExerciseRow(
    exercise: OrganizableExercise, busy: Boolean, canUp: Boolean, canDown: Boolean,
    lifted: Boolean, modifier: Modifier, handle: Modifier, offset: () -> Float, move: (Int) -> Unit,
) {
    val scale by animateFloatAsState(if (lifted) 1.02f else 1f, label = "Grip scale")
    val elevation by animateDpAsState(if (lifted) 8.dp else 0.dp, label = "Grip elevation")
    val actions = buildList {
        if (!busy && canUp) add(CustomAccessibilityAction("Move up") { move(-1); true })
        if (!busy && canDown) add(CustomAccessibilityAction("Move down") { move(1); true })
    }
    Row(
        modifier.fillMaxWidth().heightIn(min = 56.dp)
            .graphicsLayer {
                translationY = offset()
                scaleX = scale
                scaleY = scale
                shadowElevation = elevation.toPx()
                shape = controlShape
            }
            .background(colors[if (lifted) Tone.Surface2 else Tone.Surface1], controlShape)
            .then(if (lifted) Modifier.border(1.dp, colors[Tone.Accent], controlShape) else Modifier)
            .padding(start = Space.md)
            .semantics { customActions = actions },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(exercise.name, style = MaterialTheme.typography.titleSmall)
            Muted(exercise.progress)
        }
        ExerciseGrip(exercise.name, busy, canUp, canDown, handle, move)
    }
}

@Composable
private fun ExerciseGrip(
    name: String, busy: Boolean, canUp: Boolean, canDown: Boolean, handle: Modifier, move: (Int) -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    val ink = colors[Tone.Ink3]
    Box {
        Canvas(Modifier.size(48.dp).then(handle)
            .clickable(enabled = !busy, role = Role.Button, onClickLabel = "Reorder $name") { menu = true }
            .semantics { contentDescription = "Reorder $name" }) {
            for (bar in -1..1) {
                val y = center.y + bar * 4.dp.toPx()
                drawLine(ink, Offset(center.x - 7.dp.toPx(), y), Offset(center.x + 7.dp.toPx(), y),
                    strokeWidth = 1.5.dp.toPx(), cap = StrokeCap.Round)
            }
        }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(text = { Text("Move up") }, enabled = !busy && canUp,
                onClick = { menu = false; move(-1) })
            DropdownMenuItem(text = { Text("Move down") }, enabled = !busy && canDown,
                onClick = { menu = false; move(1) })
        }
    }
}

private class ExerciseDrag {
    var id by mutableStateOf<String?>(null)
        private set
    var top by mutableStateOf(0f)
    var drop by mutableStateOf<ExerciseDrop?>(null)
    private var height = 0
    private val center get() = top + height / 2f

    fun start(exercise: String, list: LazyListState): Boolean {
        if (id != null) return false
        val item = list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == exercise } ?: return false
        top = item.offset + offset(exercise, list)
        height = item.size
        drop = null
        id = exercise
        return true
    }

    fun end(exercise: String): Boolean {
        if (id != exercise) return false
        drop = ExerciseDrop(exercise, top)
        id = null
        return true
    }

    fun offset(exercise: String, list: LazyListState): Float {
        if (id != exercise && drop?.id != exercise) return 0f
        val item = list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == exercise } ?: return 0f
        val released = drop?.takeIf { it.id == exercise }
        return if (released != null) (released.top - item.offset) * released.remaining.value
            else top - item.offset
    }

    fun crossedSlot(list: LazyListState, order: List<String>): Pair<Int, Int>? {
        val source = order.indexOf(id ?: return null)
        val visible = list.layoutInfo.visibleItemsInfo
        // Wait for the preceding move to lay out before testing the next neighbor.
        if (visible.none { it.key == id && it.index == source }) return null
        val above = visible.firstOrNull { it.index < source && center < it.offset + it.size / 2f }
        val below = visible.lastOrNull { it.index > source && center > it.offset + it.size / 2f }
        val destination = above ?: below ?: return null
        return source to destination.index
    }

    fun edgeScroll(list: LazyListState): Float {
        val layout = list.layoutInfo
        val edge = (layout.viewportEndOffset - layout.viewportStartOffset) * .17f
        val y = center.coerceIn(layout.viewportStartOffset.toFloat(), layout.viewportEndOffset.toFloat())
        val above = (layout.viewportStartOffset + edge - y).coerceIn(0f, edge)
        val below = (y - (layout.viewportEndOffset - edge)).coerceIn(0f, edge)
        return (below - above) * .28f
    }
}

private class ExerciseDrop(val id: String, val top: Float) {
    val remaining = Animatable(1f)
}

@Composable
internal fun SupersetDialog(
    exercises: List<OrganizableExercise>,
    selected: List<String>,
    existing: Boolean,
    unavailable: Set<String>,
    autoAdvance: Boolean,
    busy: Boolean,
    dismiss: () -> Unit,
    save: (List<String>, Boolean) -> Unit,
) {
    var members by rememberSaveable { mutableStateOf(ArrayList(selected)) }
    var advance by rememberSaveable { mutableStateOf(autoAdvance) }
    AlertDialog(
        onDismissRequest = { if (!busy) dismiss() },
        title = { Text(if (existing) "Edit superset" else "Create superset") },
        text = {
            Column {
                Muted("Select at least two exercises in training order. Rest starts after each round.")
                LazyColumn(Modifier.heightIn(max = (LocalConfiguration.current.screenHeightDp * .35f).dp)) {
                    itemsIndexed(exercises, key = { _, exercise -> exercise.id }) { _, exercise ->
                        val number = members.indexOf(exercise.id)
                        SupersetChoice(
                            if (number >= 0) "${number + 1}. ${exercise.name}" else exercise.name,
                            number >= 0, !busy && exercise.id !in unavailable,
                        ) { checked ->
                            members = ArrayList(if (checked) members + exercise.id else members - exercise.id)
                        }
                    }
                }
                SupersetChoice("Open the next exercise automatically", advance, !busy) { advance = it }
            }
        },
        confirmButton = {
            TextButton(onClick = { save(members.toList(), advance) }, enabled = !busy && members.size >= 2) {
                Text(if (existing) "Save" else "Create")
            }
        },
        dismissButton = { TextButton(onClick = dismiss, enabled = !busy) { Text("Cancel") } },
    )
}

@Composable
private fun SupersetChoice(label: String, selected: Boolean, enabled: Boolean, change: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
        .toggleable(value = selected, enabled = enabled, role = Role.Checkbox, onValueChange = change),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
        Checkbox(selected, onCheckedChange = null, enabled = enabled)
        Text(label, color = colors[if (enabled) Tone.Ink1 else Tone.Ink3])
    }
}
