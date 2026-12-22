package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.MuscleGroup
import com.yuanjiasu.syntax.domain.exerciseKey

@Composable
internal fun LibraryScreen(model: SyntaxViewModel, open: (Exercise) -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    var filter by rememberSaveable { mutableStateOf("All") }
    var creating by rememberSaveable { mutableStateOf(false) }
    val exercises = model.exercises
    val history = model.vault.snapshot.history
    val results = remember(exercises, query, filter, history) {
        Exercise.search(exercises.filter { exercise ->
            when (filter) {
                "All" -> true
                "Logged" -> history.hasLogged(exercise)
                "Custom" -> exercise.custom
                else -> exercise.libraryGroup()?.name == filter
            }
        }, query)
    }
    val listState = rememberLazyListState()
    Column {
        Row(Modifier.padding(horizontal = Space.lg, vertical = Space.sm), verticalAlignment = Alignment.CenterVertically) {
            SearchBox(query, {
                if (it != query) {
                    query = it
                    listState.requestScrollToItem(0)
                }
            }, "Search exercises", Modifier.weight(1f))
            IconButton(onClick = { creating = true }, enabled = model.ready && !model.busy) {
                Icon(Icons.Filled.Add, "New custom exercise", tint = colors[Tone.Accent])
            }
        }
        LibraryFilters(filter) { filter = it; listState.requestScrollToItem(0) }
        LazyColumn(state = listState,
            contentPadding = PaddingValues(start = Space.lg, end = Space.lg, bottom = Space.xl)) {
            if (results.isEmpty()) item { EmptyContent("No exercises found", "Try another name or muscle group.") }
            else libraryResults(results, query, open)
        }
    }
    if (creating) CustomExerciseEditor(model, null, { creating = false }) { creating = false }
}

@Composable
private fun LibraryFilters(filter: String, select: (String) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Space.lg),
        horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
        (listOf("All", "Logged", "Custom") + MuscleGroup.entries.map { it.name }).forEach { label ->
            FilterChip(selected = filter == label, onClick = { select(label) }, label = { Text(label) },
                colors = FilterChipDefaults.filterChipColors(
                    labelColor = colors[Tone.Ink2], selectedContainerColor = colors[Tone.AccentWash],
                    selectedLabelColor = colors[Tone.Accent]))
        }
    }
}

private fun LazyListScope.libraryResults(results: List<Exercise>, query: String, open: (Exercise) -> Unit) {
    if (query.isNotBlank()) {
        libraryRows(results, query, open)
        return
    }
    val groups = results.groupBy { it.libraryGroup() }
    (MuscleGroup.entries + listOf(null)).forEach { group ->
        val entries = groups[group].orEmpty()
        if (entries.isNotEmpty()) {
            item(key = "section-$group") {
                SectionLabel(group?.name ?: "Other", Modifier.padding(top = Space.lg, bottom = Space.sm))
            }
            libraryRows(entries, query, open)
        }
    }
}

private fun LazyListScope.libraryRows(exercises: List<Exercise>, query: String, open: (Exercise) -> Unit) {
    items(exercises, key = { "exercise-${it.name.exerciseKey()}" }) { exercise ->
        ExerciseRow(exercise, exercise.matchedAlias(query), { open(exercise) }) {
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = colors[Tone.Ink3])
        }
        Rule()
    }
}

private fun Exercise.libraryGroup() = MuscleGroup.from(group) ?: primary.firstNotNullOfOrNull(MuscleGroup::from)
