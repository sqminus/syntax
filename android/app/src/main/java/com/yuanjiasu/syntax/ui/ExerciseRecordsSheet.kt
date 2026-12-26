package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.ExerciseRecords

internal object ExerciseRecordsCopy {
    const val MENU = "Exercise & PRs"
}

/** Best set, progression and recent sessions for the exercise being logged. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ExerciseRecordsSheet(model: SyntaxViewModel, exercise: Exercise, dismiss: () -> Unit) {
    val history = model.vault.snapshot.history
    val records = remember(history, exercise) { ExerciseRecords.of(history.exercise(exercise), exercise.mode) }
    val unit = model.settings.unit
    ModalBottomSheet(onDismissRequest = dismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = colors[Tone.Surface0]) {
        LazyColumn(contentPadding = PaddingValues(start = Space.lg, end = Space.lg, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.md)) {
            item { Text(LocalCatalogLanguage.current.name(exercise), style = MaterialTheme.typography.titleLarge) }
            item {
                StatStrip(listOf("Sessions" to records.sessions.toString(),
                    "Best" to (records.best?.display(unit) ?: "—")), valueLines = 3)
            }
            item { SectionLabel("Recent sessions") }
            if (records.recent.isEmpty()) item { Muted(stringResource(R.string.ui_no_history)) }
            else exerciseHistoryItems(records.recent, unit)
        }
    }
}
