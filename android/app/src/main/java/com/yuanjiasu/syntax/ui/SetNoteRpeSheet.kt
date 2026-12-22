package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import com.yuanjiasu.syntax.domain.SetAnnotation
import com.yuanjiasu.syntax.domain.quantity

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun SetNoteRpeSheet(
    ordinal: Int, initial: SetAnnotation, saving: Boolean, dismiss: () -> Unit, error: String? = null,
    save: (SetAnnotation) -> Unit,
) {
    var rpe by rememberSaveable { mutableStateOf(initial.rpe) }
    var note by rememberSaveable { mutableStateOf(initial.note.orEmpty()) }
    fun commit() = save(SetAnnotation(rpe, SetAnnotation.cleanNote(note)))
    ModalBottomSheet(onDismissRequest = { if (!saving) dismiss() }, containerColor = colors[Tone.Surface0],
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(start = Space.lg, end = Space.lg, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.md)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = dismiss, enabled = !saving) { Text(stringResource(R.string.ui_cancel)) }
                Text(stringResource(R.string.ui_set_count, ordinal), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                TextButton(onClick = ::commit, enabled = !saving) { Text(stringResource(R.string.ui_save)) }
            }
            if (error != null) Text(error, color = MaterialTheme.colorScheme.error)
            val noRpe = stringResource(R.string.ui_no_rpe)
            SectionLabel("RPE")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                FilterChip(selected = rpe == null, onClick = { rpe = null }, enabled = !saving, label = { Text(stringResource(R.string.ui_none)) },
                    modifier = Modifier.semantics { contentDescription = noRpe })
                SetAnnotation.rpeChoices.forEach { value ->
                    FilterChip(selected = rpe == value, onClick = { rpe = value }, enabled = !saving,
                        label = { Text(quantity(value)) },
                        modifier = Modifier.semantics { contentDescription = "RPE ${quantity(value)}" })
                }
            }
            SectionLabel(stringResource(R.string.ui_note))
            OutlinedTextField(note, { note = it }, Modifier.fillMaxWidth(), enabled = !saving, singleLine = true,
                placeholder = { Text(stringResource(R.string.ui_note_e_g_paused_felt_light)) }, shape = controlShape,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done))
        }
    }
}
