package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.saveable.Saver
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import com.yuanjiasu.syntax.R
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.sdk.SetRecord

/** What the exercise picker is open for. Replace names its target by id, so reordering can't retarget it. */
internal sealed interface ExercisePicker {
    data object Add : ExercisePicker
    data class Replace(val exerciseId: String) : ExercisePicker

    companion object {
        private const val ADD = "add"
        val Saver = Saver<ExercisePicker?, String>(
            save = { picker ->
                when (picker) {
                    null -> null
                    Add -> ADD
                    is Replace -> picker.exerciseId
                }
            },
            restore = { if (it == ADD) Add else Replace(it) },
        )
    }
}

internal data class LoggedSetEdit(val exerciseId: String, val set: SetRecord)

@Composable
internal fun loggedSetsRemoved(count: Int): String =
    pluralStringResource(R.plurals.workout_logged_sets_removed, count, count)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ExerciseGuideSheet(exercise: Exercise, dismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = dismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = colors[Tone.Surface0]) {
        Column(Modifier.verticalScroll(rememberScrollState())
            .padding(start = Space.lg, end = Space.lg, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.md)) {
            Text(LocalCatalogLanguage.current.name(exercise), style = MaterialTheme.typography.titleLarge)
            ExerciseGuide(exercise)
        }
    }
}
