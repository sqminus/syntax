package com.yuanjiasu.syntax.ui

import androidx.compose.runtime.staticCompositionLocalOf
import com.yuanjiasu.syntax.domain.CatalogLanguage
import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import android.content.Context
import android.util.Xml
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.asComposePath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.graphics.PathParser
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.ExerciseVisit
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.exerciseKey
import com.yuanjiasu.syntax.domain.humanDate
import com.yuanjiasu.syntax.domain.label
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import org.xmlpull.v1.XmlPullParser

internal val LocalCatalogLanguage = staticCompositionLocalOf { CatalogLanguage.English }

@Composable
internal fun ExerciseRow(exercise: Exercise, alias: String?, onClick: () -> Unit, trailing: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = Space.sm),
        horizontalArrangement = Arrangement.spacedBy(Space.md), verticalAlignment = Alignment.CenterVertically) {
        Thumb(exercise, Modifier.size(46.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            val language = LocalCatalogLanguage.current
            val title = language.name(exercise)
            Text(title, style = MaterialTheme.typography.titleMedium)
            (if (title != exercise.name) exercise.name else alias)?.let { Muted(it) }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                Box(Modifier.size(7.dp).background(muscleColor(exercise), CircleShape))
                Muted(listOf(language.group(exercise.group), language.equipment(exercise),
                    if (exercise.custom) stringResource(R.string.ui_custom_filter) else "").filter { it.isNotBlank() }.joinToString(" · "),
                    maxLines = 1)
            }
        }
        trailing()
    }
}

internal fun LazyListScope.exerciseHistoryItems(
    history: List<ExerciseVisit>, units: WeightUnit, onWorkout: ((String) -> Unit)? = null,
) {
    if (history.isEmpty()) item {
        EmptyContent(stringResource(R.string.exercise_history_empty), stringResource(R.string.exercise_history_hint))
    }
    items(history, key = { it.workout.path }) { visit ->
        val modifier = if (onWorkout != null) Modifier.clickable { onWorkout(visit.workout.path) } else Modifier
        SyntaxCard(modifier) {
            Text(visit.workout.title, style = MaterialTheme.typography.titleMedium)
            visit.workout.date?.let { Muted(it.humanDate()) }
            visit.sets.forEach { Text(it.label(units)) }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AddExerciseSheet(
    exercises: List<Exercise>,
    replacement: Boolean,
    dismiss: () -> Unit,
    add: (List<Exercise>) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    var selectedNames by rememberSaveable { mutableStateOf(ArrayList<String>()) }
    val selected = remember(exercises, selectedNames) {
        selectedNames.map { name ->
            exercises.firstOrNull { it.name.exerciseKey() == name.exerciseKey() }
                ?: Exercise(name, Exercise.defaultMode(name), custom = true)
        }
    }
    val language = LocalCatalogLanguage.current
    val index = remember(exercises, language) { language.index(exercises) }
    val results = remember(index, query) { index.search(query) }
    val listState = rememberLazyListState()
    val searchFocus = remember { FocusRequester() }
    fun choose(picked: Exercise) {
        if (replacement) add(listOf(picked))
        else selectedNames = ArrayList(
            if (selectedNames.any { it.exerciseKey() == picked.name.exerciseKey() })
                selectedNames.filterNot { it.exerciseKey() == picked.name.exerciseKey() } else selectedNames + picked.name)
    }
    val customName = query.trim().replace(Regex("\\s+"), " ")
    val canAddCustom = remember(index, customName) {
        customName.isNotBlank() && !index.containsNameOrAlias(customName)
    }
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(onDismissRequest = dismiss, sheetState = sheet, containerColor = colors[Tone.Surface1]) {
        val keyboard = LocalSoftwareKeyboardController.current
        LaunchedEffect(sheet) {
            snapshotFlow { sheet.currentValue }.first { it != SheetValue.Hidden }
            searchFocus.requestFocus()
            withFrameNanos { }
            keyboard?.show()
        }
        Column(Modifier.padding(horizontal = Space.lg).fillMaxWidth()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(if (replacement) stringResource(R.string.ui_replace_exercise) else stringResource(R.string.ui_add_exercises),
                    Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                if (!replacement) TextButton(onClick = { add(selected) }, enabled = selected.isNotEmpty()) {
                    Text(if (selected.isEmpty()) stringResource(R.string.ui_add) else stringResource(R.string.ui_add_count, selected.size))
                }
            }
            SearchBox(query, {
                if (it != query) {
                    query = it
                    listState.requestScrollToItem(0)
                }
            }, stringResource(R.string.ui_enter_name), Modifier.padding(vertical = Space.sm).focusRequester(searchFocus))
            LazyColumn(Modifier.weight(1f, fill = false), state = listState,
                contentPadding = PaddingValues(bottom = Space.xl)) {
                if (canAddCustom) item {
                    val custom = Exercise(customName, Exercise.defaultMode(customName), custom = true)
                    TextButton(onClick = { choose(custom) }) {
                        Text(stringResource(if (custom in selected) R.string.exercise_chosen
                            else R.string.exercise_use, customName))
                    }
                }
                items(results, key = { it.name.exerciseKey() }) { exercise ->
                    ExerciseRow(exercise, exercise.matchedAlias(query), { choose(exercise) }) {
                        if (!replacement) Checkbox(exercise in selected, onCheckedChange = null)
                        else Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null)
                    }
                    Rule()
                }
            }
        }
    }
}

@Composable
internal fun ExerciseGuide(exercise: Exercise) {
    var frame by remember(exercise.name) { mutableIntStateOf(0) }
    var playing by remember(exercise.name) { mutableStateOf(true) }
    val context = LocalContext.current
    val frames = remember(context, exercise.illustration) {
        (1..3).filter { number -> exercise.frameAsset(number)?.let { svgPath(context, it) } != null }
    }
    LaunchedEffect(frames, playing) {
        if (playing && frames.size > 1) {
            while (true) {
                delay(700)
                frame = frame.inc() % frames.size
            }
        }
    }
    SyntaxCard {
        val frameIndex = frame % frames.size.coerceAtLeast(1)
        val illustration = frames.getOrNull(frameIndex)
        if (illustration != null) {
            val description = stringResource(R.string.exercise_form, LocalCatalogLanguage.current.name(exercise))
            Thumb(exercise, Modifier.fillMaxWidth().height(210.dp).semantics {
                contentDescription = description
            }, illustration)
        }
        if (frames.size > 1) {
            FrameControls(frameIndex, frames.size, playing, { playing = !playing }) {
                playing = false
                frame = (frameIndex + 1) % frames.size
            }
        }
        if (exercise.equipment.isNotBlank()) {
            Column {
                SectionLabel(stringResource(R.string.exercise_equipment))
                Text(LocalCatalogLanguage.current.equipment(exercise).replace('-', ' '))
            }
        }
    }
}

@Composable
private fun FrameControls(index: Int, count: Int, playing: Boolean, toggle: () -> Unit, advance: () -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically) {
        TextButton(onClick = toggle) { Text(stringResource(if (playing) R.string.exercise_pause else R.string.exercise_play)) }
        Muted("${index + 1} / $count")
        TextButton(onClick = advance) { Text(stringResource(R.string.exercise_next_frame)) }
    }
}

private fun Exercise.frameAsset(frame: Int) = illustration?.let { "illustrations/ex-$it-$frame.svg" }

@Composable
internal fun Thumb(exercise: Exercise, modifier: Modifier, frame: Int = 1) {
    val context = LocalContext.current
    val asset = exercise.frameAsset(frame)
    val path = remember(asset) { asset?.let { svgPath(context, it) } }
    val ink = colors[Tone.Ink1]
    val accent = muscleColor(exercise)
    Box(modifier.background(colors[Tone.Surface2], controlShape), contentAlignment = Alignment.Center) {
        if (path == null) Icon(Icons.Filled.Person, null, Modifier.size(24.dp), tint = accent)
        else Canvas(Modifier.matchParentSize().padding(2.dp)) {
            val side = size.minDimension
            scale(side / 512f, side / 512f, pivot = Offset.Zero) {
                val x = (size.width - side) * 256f / side
                val y = (size.height - side) * 256f / side
                val positioned = Path().apply { addPath(path, Offset(x, y)); fillType = PathFillType.EvenOdd }
                drawPath(positioned, ink)
            }
        }
    }
}

@Composable
internal fun ThumbStrip(names: List<String>, exercise: (String) -> Exercise) {
    Row(horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
        names.distinct().take(5).forEach { Thumb(exercise(it), Modifier.size(32.dp)) }
    }
}

@Composable
private fun muscleColor(exercise: Exercise) = colors[when {
    exercise.mode.hasDistance -> Tone.CatCardio
    exercise.group in listOf("chest", "shoulders", "triceps", "front-delts") -> Tone.CatPush
    exercise.group in listOf("legs", "quads", "hamstrings", "glutes", "calves") -> Tone.CatLegs
    exercise.group == "core" -> Tone.CatCore
    else -> Tone.CatPull
}]

private val artwork = android.util.LruCache<String, Path>(96)

private fun svgPath(context: Context, asset: String): Path? {
    artwork.get(asset)?.let { return it }
    return runCatching {
        context.assets.open(asset).use { input ->
            val parser = Xml.newPullParser().apply { setInput(input, "UTF-8") }
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.START_TAG && parser.name == "path") {
                    val path = PathParser.createPathFromPathData(parser.getAttributeValue(null, "d"))
                        ?.asComposePath() ?: return null
                    path.fillType = PathFillType.EvenOdd
                    artwork.put(asset, path)
                    return path
                }
            }
            null
        }
    }.getOrNull()
}
