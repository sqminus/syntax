package com.yuanjiasu.syntax.ui

import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.ExerciseVisit
import com.yuanjiasu.syntax.domain.bestSet
import com.yuanjiasu.syntax.domain.WeightUnit
import java.time.LocalDate

@Composable
internal fun ExerciseDetailRoute(
    model: SyntaxViewModel, name: String, back: () -> Unit, rename: (String) -> Unit,
    onWorkout: (String) -> Unit,
) {
    val exercise = model.exercise(name)
    val history = model.vault.snapshot.history
    val visits = remember(history, exercise) {
        history.exercise(exercise).filter { inHistoryWindow(it.workout.date, LocalDate.now()) }
            .filter { it.sets.isNotEmpty() }
    }
    PageHeader(LocalCatalogLanguage.current.name(exercise), back = back) {
        if (exercise in model.vault.snapshot.custom) CustomExerciseActions(exercise, model, rename, back)
    }
    ExerciseDetail(exercise, visits, model.settings.unit, onWorkout)
}

@Composable
private fun ExerciseDetail(
    exercise: Exercise, history: List<ExerciseVisit>, units: WeightUnit,
    onWorkout: (String) -> Unit,
) {
    val best = remember(history, exercise.mode) { bestSet(history, exercise.mode) }
    LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
        item {
            StatStrip(listOf(stringResource(R.string.exercise_sessions) to history.size.toString(), stringResource(R.string.exercise_best) to (best?.display(units) ?: "—")),
                valueLines = 3)
        }
        if (exercise.illustration != null || exercise.equipment.isNotBlank()) item { ExerciseGuide(exercise) }
        if (exercise.primary.isNotEmpty() || exercise.secondary.isNotEmpty()) item {
            MuscleMapView(exercise.primary, exercise.secondary)
        }
        if (exercise.instructions.isNotEmpty()) item { FormCues(LocalCatalogLanguage.current.instructions(exercise)) }
        item { SectionLabel(stringResource(R.string.exercise_history)) }
        exerciseHistoryItems(history, units, onWorkout)
    }
}

@Composable
private fun FormCues(instructions: List<String>) {
    SyntaxCard {
        SectionLabel(stringResource(R.string.exercise_form_cues))
        Column(verticalArrangement = Arrangement.spacedBy(Space.sm)) {
            instructions.forEach { Text(it, style = MaterialTheme.typography.bodyMedium) }
        }
    }
}
