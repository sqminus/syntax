package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/** Edits the workout-level note, stored as the `>` quote under the heading. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SessionNoteSheet(
    initial: String?, saving: Boolean, dismiss: () -> Unit, error: String? = null, save: (String?) -> Unit,
) {
    var note by rememberSaveable { mutableStateOf(initial.orEmpty()) }
    ModalBottomSheet(onDismissRequest = { if (!saving) dismiss() }, containerColor = colors[Tone.Surface0],
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(start = Space.lg, end = Space.lg, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.md)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = dismiss, enabled = !saving) { Text(stringResource(R.string.ui_cancel)) }
                Text(if (initial == null) stringResource(R.string.ui_add_session_note) else stringResource(R.string.ui_edit_session_note), Modifier.weight(1f),
                    style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
                TextButton(onClick = { save(note.trim().ifEmpty { null }) }, enabled = !saving) { Text(stringResource(R.string.ui_save)) }
            }
            if (error != null) Text(error, color = MaterialTheme.colorScheme.error)
            OutlinedTextField(note, { note = it }, Modifier.fillMaxWidth().heightIn(min = 120.dp), enabled = !saving,
                placeholder = { Text(stringResource(R.string.ui_session_note)) }, shape = controlShape)
            if (note.isNotEmpty()) TextButton(onClick = { note = "" }, enabled = !saving) {
                Text(stringResource(R.string.ui_clear_note), color = colors[Tone.Red])
            }
        }
    }
}
