package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.DistanceUnit
import com.yuanjiasu.syntax.domain.GymField
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.gymFields
import com.yuanjiasu.syntax.domain.label
import com.yuanjiasu.syntax.sdk.SetRecord

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ActiveSetFields(
    input: SetInput, mode: SetMode, unit: WeightUnit, distance: DistanceUnit, ordinal: Int, enabled: Boolean,
    focused: GymField?, focus: (GymField) -> Unit, play: (() -> Unit)?, log: () -> Unit,
) {
    val canLog = enabled && runCatching { input.spec(mode, unit, distance) }.isSuccess
    val requester = remember { BringIntoViewRequester() }
    LaunchedEffect(focused) {
        if (focused != null) {
            withFrameNanos {}
            requester.bringIntoView()
        }
    }
    Row(Modifier.fillMaxWidth().bringIntoViewRequester(requester),
        verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
        mode.gymFields.forEach { field ->
            val label = when (field) {
                GymField.Weight -> unit.label.uppercase()
                GymField.Distance -> distance.header
                GymField.Reps -> stringResource(R.string.ui_reps_header)
                GymField.Time -> stringResource(R.string.ui_time_header)
            }
            val title = stringResource(when (field) {
                GymField.Weight -> R.string.ui_weight
                GymField.Distance -> R.string.ui_distance
                GymField.Reps -> R.string.ui_reps
                GymField.Time -> R.string.ui_time
            })
            val display = field.display(input, mode, distance)
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                Text(label, color = colors[Tone.Ink2], style = MaterialTheme.typography.labelSmall, maxLines = 1)
                GymValue(display, if (field == GymField.Time) "m:ss" else "—", stringResource(R.string.keypad_value, title, ordinal, label),
                    focused == field, enabled) { focus(field) }
            }
        }
        if (play != null) GymKey("▶", Modifier.width(44.dp), stringResource(R.string.keypad_start_timer), enabled, action = play)
        GymKey("✓", Modifier.width(44.dp), stringResource(R.string.keypad_log, ordinal), canLog, green = true, action = log)
    }
}

@Composable
internal fun GymValue(
    value: String, placeholder: String, label: String, selected: Boolean, enabled: Boolean, click: () -> Unit,
) {
    Box(Modifier.fillMaxWidth().heightIn(min = 44.dp)
        .background(colors[if (selected) Tone.AccentWash else Tone.Surface2], controlShape)
        .border(if (selected) 2.dp else 1.dp, colors[if (selected) Tone.Accent else Tone.Line], controlShape)
        .clickable(enabled = enabled, role = Role.Button, onClick = click)
        .semantics { contentDescription = label }.padding(horizontal = Space.xs),
        contentAlignment = Alignment.Center) {
        Text(value.ifEmpty { placeholder },
            style = MaterialTheme.typography.titleMedium.copy(fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.Bold, textAlign = TextAlign.Center),
            color = colors[if (value.isEmpty()) Tone.Ink3 else Tone.Ink1],
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
internal fun PreviousSetChip(previous: SetRecord, unit: WeightUnit, enabled: Boolean, fill: () -> Unit) {
    Text("↙ ${previous.label(unit)}",
        Modifier.background(colors[Tone.Surface2], controlShape)
            .clickable(enabled = enabled, role = Role.Button, onClickLabel = "Use previous set", onClick = fill)
            .padding(horizontal = Space.sm, vertical = Space.xs),
        color = colors[Tone.Ink2], style = MaterialTheme.typography.labelMedium)
}
