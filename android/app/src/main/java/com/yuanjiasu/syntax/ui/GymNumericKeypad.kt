package com.yuanjiasu.syntax.ui

import android.view.HapticFeedbackConstants
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.yuanjiasu.syntax.domain.PlateCalculator
import com.yuanjiasu.syntax.domain.quantity

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.DistanceUnit
import com.yuanjiasu.syntax.domain.GymCommit
import com.yuanjiasu.syntax.domain.GymField
import com.yuanjiasu.syntax.domain.GymKeypadState
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.distanceUnit
import com.yuanjiasu.syntax.domain.gymFields
import com.yuanjiasu.syntax.domain.lastWorkingSet
import com.yuanjiasu.syntax.domain.workingSets

internal data class GymSelection(val exerciseId: String, val rowId: String, val keys: GymKeypadState) {
    fun resolve(workout: ActiveWorkout, model: SyntaxViewModel): GymRow? {
        if (exerciseId in workout.layout.collapsed || workout.finishAt != null) return null
        val index = workout.exercises.indexOfFirst { it.id == exerciseId }
        val draft = workout.exercises.getOrNull(index) ?: return null
        val rowIndex = draft.rows.indexOfFirst { it.id == rowId }
        val row = draft.rows.getOrNull(rowIndex) ?: return null
        if (keys.field !in draft.mode.gymFields) return null
        val logged = workout.document.exercises[index].sets
        val previous = draft.workingSets(model.vault.snapshot.history.previous(workout, index))
        val previousIndex = draft.workingSets(logged).size + draft.rows.take(rowIndex).count { !it.warmup }
        val input = draft.resolved(row, draft.lastWorkingSet(logged),
            previous.getOrNull(previousIndex) ?: previous.lastOrNull(), model.settings.unit)
        val distance = input.distanceUnit(draft.mode, workout.distanceUnit(index))
        return GymRow(index, rowIndex, draft.mode, input, row.massUnit ?: model.settings.unit, distance)
    }
}

internal data class GymRow(
    val exerciseIndex: Int, val rowIndex: Int, val mode: SetMode, val input: SetInput, val unit: WeightUnit,
    val distance: DistanceUnit,
)

@Composable
internal fun ActiveGymKeypad(
    selection: GymSelection, row: GymRow, model: SyntaxViewModel,
    select: (GymSelection?) -> Unit, onLogged: () -> Unit, enabled: Boolean,
) {
    val fields = row.mode.gymFields
    val keys = selection.keys
    val field = keys.field
    val value = field.value(row.input, row.mode)
    val index = fields.indexOf(field)
    val commit = keys.commit(row.input, row.mode, row.unit, row.distance)
    var plates by remember { mutableStateOf(false) }

    fun adjacent(offset: Int): GymSelection? {
        val next = fields.getOrNull(index + offset)
        if (next != null) return selection.copy(keys = GymKeypadState(next))
        val rows = model.workout?.exercises?.getOrNull(row.exerciseIndex)?.rows.orEmpty()
        val neighbor = rows.getOrNull(row.rowIndex + offset) ?: return null
        val edge = if (offset < 0) fields.last() else fields.first()
        return selection.copy(rowId = neighbor.id, keys = GymKeypadState(edge))
    }
    fun write(value: String) {
        model.changeInput(row.exerciseIndex, row.input.id) {
            val updated = field.write(it, row.mode, value)
            if (field == GymField.Distance) updated.copy(distanceUnit = row.distance) else updated
        }
        select(selection.copy(keys = keys.copy(replaceOnDigit = false)))
    }
    val toggle: (() -> Unit)? = when (field) {
        GymField.Weight -> ({
            model.changeInput(row.exerciseIndex, row.input.id) {
                val other = if (row.unit == WeightUnit.Kg) WeightUnit.Lb else WeightUnit.Kg
                it.copy(massUnit = other, first = row.input.first, firstEntered = row.input.first.isNotBlank())
            }
        })
        GymField.Distance -> ({
            model.changeInput(row.exerciseIndex, row.input.id) {
                it.stripDistanceUnit(row.mode).copy(distanceUnit = row.distance.toggled(model.settings.unit))
            }
        })
        else -> null
    }
    GymNumericKeypad(field.decimal, field.stepLabel(row.unit, row.distance), unitLabel(field, row.unit, row.distance),
        previous = adjacent(-1)?.let { { select(it) } }, next = adjacent(1)?.let { { select(it) } },
        enabled = enabled && !model.busy, commit = commit, toggle = toggle, done = { select(null) },
        plates = if (field == GymField.Weight && row.mode == SetMode.Strength) ({ plates = true }) else null,
        step = { write(keys.step(value, it, row.unit, row.distance)) },
        key = { write(keys.digits(value, it)) }, clear = { write("") }, backspace = { write(keys.backspace(value)) },
        save = {
            when (commit) {
                GymCommit.Next -> select(adjacent(1))
                GymCommit.Log -> model.log(row.exerciseIndex, row.input.id) { select(null); onLogged() }
                GymCommit.Disabled -> Unit
            }
        })
    if (plates) KeypadPlateCalculator(model, row, value) { plates = false }
}

@Composable
private fun KeypadPlateCalculator(model: SyntaxViewModel, row: GymRow, value: String, dismiss: () -> Unit) {
    val seed = PlateCalculator.parse(value) ?: PlateCalculator.seed(
        model.workout?.document?.exercises?.getOrNull(row.exerciseIndex), row.unit).first
    PlateCalculatorSheet(seed, row.unit, dismiss) { loaded, chosen ->
        model.changeInput(row.exerciseIndex, row.input.id) {
            it.copy(first = quantity(loaded), firstEntered = true, massUnit = chosen)
        }
        dismiss()
    }
}

internal fun unitLabel(field: GymField, weight: WeightUnit, distance: DistanceUnit): String? = when (field) {
    GymField.Weight -> weight.label
    GymField.Distance -> distance.label
    GymField.Reps, GymField.Time -> null
}

@Composable
internal fun GymNumericKeypad(
    decimal: Boolean, stepLabel: String, unit: String?, previous: (() -> Unit)?, next: (() -> Unit)?,
    enabled: Boolean, commit: GymCommit, toggle: (() -> Unit)?, done: () -> Unit, step: (Int) -> Unit,
    key: (String) -> Unit, clear: () -> Unit, backspace: () -> Unit, save: () -> Unit, commitLabel: String = stringResource(R.string.ui_log_set),
    plates: (() -> Unit)? = null,
) {
    Surface(Modifier.fillMaxWidth(), color = colors[Tone.Surface1]) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Rule()
            Column(Modifier.widthIn(max = 520.dp).fillMaxWidth().padding(Space.xs),
                verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                    Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                        GymKey("−$stepLabel", enabled = enabled, compact = true,
                            haptic = HapticFeedbackConstants.CLOCK_TICK) { step(-1) }
                        GymKey("+$stepLabel", enabled = enabled, compact = true,
                            haptic = HapticFeedbackConstants.CLOCK_TICK) { step(1) }
                        if (unit != null) GymKey(unit, description = stringResource(R.string.keypad_toggle_unit, unit),
                            enabled = enabled && toggle != null, compact = true) { toggle?.invoke() }
                        if (plates != null) GymKey(stringResource(R.string.keypad_plates), enabled = enabled, compact = true, action = plates)
                        GymKey(stringResource(R.string.keypad_previous), enabled = enabled && previous != null, compact = true) { previous?.invoke() }
                        GymKey(stringResource(R.string.keypad_next), enabled = enabled && next != null, compact = true) { next?.invoke() }
                    }
                    GymKey(stringResource(R.string.ui_done), compact = true, action = done)
                }
                GymDigitGrid(decimal, enabled, commit, key, clear, backspace, save, commitLabel)
            }
        }
    }
}

@Composable
private fun GymDigitGrid(
    decimal: Boolean, enabled: Boolean, commit: GymCommit, key: (String) -> Unit,
    clear: () -> Unit, backspace: () -> Unit, save: () -> Unit, commitLabel: String,
) {
    val gap = Space.xs
    Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
        Column(Modifier.weight(3f), verticalArrangement = Arrangement.spacedBy(gap)) {
            listOf(listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9"),
                listOf(".", "0", "00")).forEach { digits ->
                Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
                    digits.forEach { digit ->
                        GymKey(digit, Modifier.weight(1f), enabled = enabled && (digit != "." || decimal)) { key(digit) }
                    }
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(gap)) {
            GymKey(stringResource(R.string.keypad_clear), Modifier.fillMaxWidth(), enabled = enabled, action = clear)
            GymKey("⌫", Modifier.fillMaxWidth(), stringResource(R.string.keypad_delete), enabled, action = backspace)
            GymKey(if (commit == GymCommit.Next) "→" else "✓",
                Modifier.fillMaxWidth().heightIn(min = 88.dp + gap),
                if (commit == GymCommit.Next) stringResource(R.string.keypad_next_required) else commitLabel,
                enabled && commit != GymCommit.Disabled, green = true, action = save)
        }
    }
}

@Composable
internal fun GymKey(
    label: String, modifier: Modifier = Modifier, description: String = label, enabled: Boolean = true,
    compact: Boolean = false, green: Boolean = false,
    haptic: Int = HapticFeedbackConstants.KEYBOARD_TAP, action: () -> Unit,
) {
    val background = colors[if (green && enabled) Tone.Green else Tone.Surface2]
    val ink = colors[if (green && enabled) Tone.OnGreen else if (enabled) Tone.Ink1 else Tone.Ink3]
    val view = LocalView.current
    Box(modifier.background(background, controlShape)
        .clickable(enabled = enabled, role = Role.Button) {
            view.performHapticFeedback(haptic)
            action()
        }
        .semantics { if (description != label) contentDescription = description }
        .heightIn(min = if (compact) 40.dp else 44.dp)
        .padding(horizontal = if (compact) 7.dp else Space.xs), contentAlignment = Alignment.Center) {
        Text(label, color = ink, style = if (compact) MaterialTheme.typography.labelMedium
            else MaterialTheme.typography.titleMedium.copy(fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold))
    }
}
