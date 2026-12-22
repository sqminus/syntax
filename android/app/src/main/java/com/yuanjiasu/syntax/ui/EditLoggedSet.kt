package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.yuanjiasu.syntax.domain.DistanceUnit
import com.yuanjiasu.syntax.domain.GymCommit
import com.yuanjiasu.syntax.domain.GymField
import com.yuanjiasu.syntax.domain.GymKeypadState
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.gymFields
import com.yuanjiasu.syntax.domain.loggedDistanceUnit
import com.yuanjiasu.syntax.domain.mode
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord

@Composable
internal fun EditLoggedSet(
    set: SetRecord, unit: WeightUnit, dismiss: () -> Unit, saving: Boolean = false, error: String? = null,
    title: String = "Edit set", initial: SetInput = SetInput.from(set, unit),
    valid: (SetInput) -> Boolean = { runCatching { it.editedSpec(set, unit) }.isSuccess },
    save: (SetInput) -> Unit,
) {
    val mode = requireNotNull(set.mode())
    val fields = mode.gymFields.filterNot { it == GymField.Time && set.body is SetBodyView.Distance }
    val originalDistance = initial.distanceUnit(mode, set.loggedDistanceUnit() ?: DistanceUnit.longDistance(unit))
    var distance by remember(set) { mutableStateOf(originalDistance) }
    var values by remember(set, unit) { mutableStateOf(initial) }
    var keypad by remember(set) { mutableStateOf(fields.firstOrNull()?.let(::GymKeypadState)) }
    val mass = values.massUnit ?: unit
    val canSave = !saving && valid(values)
    Dialog(onDismissRequest = { if (keypad != null) keypad = null else if (!saving) dismiss() },
        properties = DialogProperties(usePlatformDefaultWidth = false)) {
        BackHandler(keypad != null) { keypad = null }
        Surface(Modifier.padding(Space.md).widthIn(max = 520.dp).fillMaxWidth(),
            color = colors[Tone.Surface1], shape = cardShape) {
            Column(Modifier.verticalScroll(rememberScrollState()).padding(Space.md),
                verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                Text(title, style = MaterialTheme.typography.titleLarge)
                EditFields(fields, values, mode, mass, distance, !saving, keypad?.field) { keypad = GymKeypadState(it) }
                if (error != null) Text(error, color = MaterialTheme.colorScheme.error)
                keypad?.let { keys ->
                    EditKeypad(keys, fields, values, mode, mass, distance, !saving, canSave,
                        select = { keypad = it }, write = { value ->
                            val text = if (keys.field == GymField.Distance && value.isNotBlank()) value + distance.label else value
                            values = keys.field.write(values, mode, text)
                        }, toggle = {
                            if (keys.field == GymField.Weight) {
                                values = values.copy(massUnit = if (mass == WeightUnit.Kg) WeightUnit.Lb else WeightUnit.Kg)
                            } else {
                                val number = keys.field.editValue(values, mode, distance)
                                distance = distance.toggled(mass)
                                if (number.isNotEmpty()) values = keys.field.write(values, mode, number + distance.label)
                            }
                        }, save = { save(values) })
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    TextButton(onClick = dismiss, enabled = !saving) { Text(stringResource(R.string.ui_cancel)) }
                    TextButton(onClick = { save(values) }, enabled = canSave) { Text(stringResource(R.string.ui_save)) }
                }
            }
        }
    }
}

@Composable
private fun EditFields(
    fields: List<GymField>, input: SetInput, mode: SetMode, mass: WeightUnit, distance: DistanceUnit,
    enabled: Boolean, focused: GymField?, select: (GymField) -> Unit,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
        fields.forEach { field ->
            val unit = unitLabel(field, mass, distance)
            val label = if (unit == null) field.title else "${field.title} ($unit)"
            val value = field.editValue(input, mode, distance)
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(label, style = MaterialTheme.typography.labelSmall)
                GymValue(value, "—", label, field == focused, enabled) { select(field) }
            }
        }
    }
}

@Composable
private fun EditKeypad(
    keys: GymKeypadState, fields: List<GymField>, input: SetInput, mode: SetMode, mass: WeightUnit, distance: DistanceUnit,
    enabled: Boolean, canSave: Boolean, select: (GymKeypadState?) -> Unit, write: (String) -> Unit,
    toggle: () -> Unit, save: () -> Unit,
) {
    val field = keys.field
    val value = field.editValue(input, mode, distance)
    val index = fields.indexOf(field)
    val unit = unitLabel(field, mass, distance)
    fun update(value: String) {
        write(value)
        select(keys.copy(replaceOnDigit = false))
    }
    GymNumericKeypad(field.decimal, field.stepLabel(mass, distance), unit,
        previous = fields.getOrNull(index - 1)?.let { { select(GymKeypadState(it)) } },
        next = fields.getOrNull(index + 1)?.let { { select(GymKeypadState(it)) } }, enabled = enabled,
        commit = if (canSave) GymCommit.Log else GymCommit.Disabled, toggle = toggle, done = { select(null) },
        step = { update(keys.step(value, it, mass, distance)) }, key = { update(keys.digits(value, it)) },
        clear = { update("") }, backspace = { update(keys.backspace(value)) }, save = save, commitLabel = "Save set")
}

internal fun GymField.editValue(input: SetInput, mode: SetMode, distance: DistanceUnit): String =
    display(input, mode, distance)
