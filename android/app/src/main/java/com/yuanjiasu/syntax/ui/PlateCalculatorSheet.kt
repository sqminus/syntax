package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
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
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.PlateBreakdown
import com.yuanjiasu.syntax.domain.PlateCalculator
import com.yuanjiasu.syntax.domain.PlateLoadout
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.quantity
import kotlin.math.sqrt

/**
 * Splits a target into plates per side, or totals plates tapped onto the bar;
 * [apply] receives the weight actually loaded, in [WeightUnit].
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlateCalculatorSheet(
    initial: Double?, initialUnit: WeightUnit, dismiss: () -> Unit, apply: ((Double, WeightUnit) -> Unit)?,
) {
    var loadout by rememberSaveable(stateSaver = PlateLoadoutSaver) {
        mutableStateOf(PlateLoadout.start(initial, initialUnit))
    }
    val breakdown = loadout.breakdown
    val unit = loadout.unit
    ModalBottomSheet(onDismissRequest = dismiss, containerColor = colors[Tone.Surface0],
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(start = Space.lg, end = Space.lg, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.md)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Plates", Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                TextButton(onClick = dismiss) { Text("Done") }
            }
            PlateInputs(loadout) { loadout = it }
            if (breakdown != null) {
                PlateDiagram(breakdown) { loadout = loadout.removePlate(it) }
                PlateResult(breakdown) { loadout = loadout.clearPlates() }
            } else Muted("Enter a target weight or add plates.")
            PlatePicker(unit) { loadout = loadout.addPlate(it) }
            if (apply != null) PrimaryButton("Apply ${breakdown?.let { "${quantity(it.loaded)} ${unit.label}" }.orEmpty()}",
                { breakdown?.let { apply(it.loaded, unit) } }, Modifier.fillMaxWidth(), breakdown != null)
        }
    }
}

@Composable
private fun PlateInputs(loadout: PlateLoadout, update: (PlateLoadout) -> Unit) {
    val text = loadout.weightText
    SyntaxCard(padding = Space.md) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(text, { update(loadout.editWeight(it)) }, Modifier.weight(1f), label = { Text("Target") },
                singleLine = true, shape = controlShape,
                isError = text.isNotBlank() && PlateCalculator.parse(text) == null,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
            WeightUnit.entries.forEach { choice ->
                FilterChip(selected = loadout.unit == choice, onClick = { update(loadout.selectUnit(choice)) },
                    label = { Text(choice.label) })
            }
        }
        SectionLabel("Bar")
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
            PlateCalculator.bars(loadout.unit).forEach { weight ->
                FilterChip(selected = loadout.bar == weight, onClick = { update(loadout.selectBar(weight)) },
                    label = { Text("${quantity(weight)} ${loadout.unit.label}") })
            }
        }
    }
}

/** One chip per plate size; a tap loads that plate on each side. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PlatePicker(unit: WeightUnit, add: (Double) -> Unit) {
    SyntaxCard(padding = Space.md) {
        SectionLabel("Add plates")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
            PlateCalculator.plates(unit).forEach { plate ->
                FilterChip(selected = false, onClick = { add(plate) }, label = { Text("+${quantity(plate)}") },
                    modifier = Modifier.semantics { contentDescription = "Add ${quantity(plate)} ${unit.label} plate" })
            }
        }
    }
}

private val PlateLoadoutSaver = Saver<PlateLoadout, ArrayList<Any?>>(
    save = { arrayListOf(it.unit.name, it.bar, it.weightText, it.manualPerSide?.let(::ArrayList)) },
    restore = { saved ->
        @Suppress("UNCHECKED_CAST")
        PlateLoadout(WeightUnit.valueOf(saved[0] as String), saved[1] as Double, saved[2] as String,
            saved[3] as List<Double>?)
    },
)

@Composable
private fun PlateResult(breakdown: PlateBreakdown, clear: () -> Unit) {
    SyntaxCard(padding = Space.md) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            SectionLabel("Each side", Modifier.weight(1f))
            if (breakdown.perSide.isNotEmpty()) TextButton(onClick = clear) { Text("Clear") }
        }
        Text(breakdown.perSide.takeIf { it.isNotEmpty() }?.joinToString(" + ") { quantity(it) } ?: "No plates",
            style = MaterialTheme.typography.titleMedium)
        Text(PlateCalculator.note(breakdown), style = MaterialTheme.typography.bodySmall,
            color = colors[if (breakdown.fit is PlateBreakdown.Fit.Remainder) Tone.Ink1 else Tone.Ink2])
    }
}

/** Bar sleeve on the left, plates outward to the right, sized by weight; tapping a plate removes it. */
@Composable
private fun PlateDiagram(breakdown: PlateBreakdown, remove: (Int) -> Unit) {
    val sleeve = colors[Tone.Ink3]
    val heavy = colors[Tone.Ink1]
    val light = colors[Tone.Ink2]
    val label = colors[Tone.Surface0]
    val measurer = rememberTextMeasurer()
    val style = MaterialTheme.typography.labelSmall.copy(color = label, fontWeight = FontWeight.Bold)
    val heaviest = PlateCalculator.plates(breakdown.unit).max()
    val summary = if (breakdown.perSide.isEmpty()) "Empty bar"
        else "Each side: ${breakdown.perSide.joinToString(", ") { quantity(it) }} ${breakdown.unit.label}. Tap a plate to remove it."
    val density = LocalDensity.current
    val spans = with(density) { plateSpans(breakdown.perSide, heaviest) { it.dp.toPx() } }
    SyntaxCard(padding = Space.md) {
        Canvas(Modifier.fillMaxWidth().height(120.dp).semantics { contentDescription = summary }
            .pointerInput(breakdown.perSide) {
                detectTapGestures { tap -> spans.indexOfFirst { tap.x in it }.takeIf { it >= 0 }?.let(remove) }
            }) {
            val middle = size.height / 2
            drawRoundRect(sleeve, Offset(0f, middle - 17.dp.toPx()), Size(10.dp.toPx(), 34.dp.toPx()),
                CornerRadius(2.dp.toPx()))
            breakdown.perSide.forEachIndexed { index, weight ->
                val ratio = maxOf(0.35, sqrt(weight / heaviest)).toFloat()
                val height = size.height * ratio
                val x = spans[index].start
                val width = spans[index].endInclusive - x
                drawRoundRect(if (ratio > 0.6f) heavy else light, Offset(x, middle - height / 2), Size(width, height),
                    CornerRadius(3.dp.toPx()))
                val text = measurer.measure(quantity(weight), style)
                if (text.size.width < height) {
                    val center = Offset(x + width / 2, middle)
                    drawContext.transform.rotate(-90f, center)
                    drawText(text, topLeft = center - Offset(text.size.width / 2f, text.size.height / 2f))
                    drawContext.transform.rotate(90f, center)
                }
            }
            val x = spans.lastOrNull()?.let { it.endInclusive + 2.dp.toPx() } ?: 12.dp.toPx()
            drawRect(sleeve, Offset(x, middle - 4.dp.toPx()), Size((size.width - x).coerceAtLeast(24.dp.toPx()), 8.dp.toPx()))
        }
    }
}

/** Horizontal pixel span of each plate, in the order drawn. */
private fun plateSpans(perSide: List<Double>, heaviest: Double, px: (Int) -> Float): List<ClosedFloatingPointRange<Float>> {
    var x = px(12)
    return perSide.map { weight ->
        val width = px(if (weight >= heaviest / 4) 14 else 11)
        (x..x + width).also { x += width + px(2) }
    }
}
