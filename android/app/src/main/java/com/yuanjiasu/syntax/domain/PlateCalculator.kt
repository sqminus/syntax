package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetUnitView
import kotlin.math.floor
import kotlin.math.roundToLong

/** How a target barbell weight splits into plates on each side. */
data class PlateBreakdown(
    val target: Double, val bar: Double, val unit: WeightUnit,
    /** Heaviest first, one entry per plate on a single side. */
    val perSide: List<Double>,
    val fit: Fit,
) {
    sealed interface Fit {
        data object Exact : Fit
        /** Target minus the loaded bar, in the same unit; always positive. */
        data class Remainder(val left: Double) : Fit
        /** The target is at or under the empty bar, so no plates go on. */
        data object BarOnly : Fit
    }

    val loaded get() = bar + 2 * perSide.sum()
}

object PlateCalculator {
    // Hundredths keep 1.25 kg plates free of floating-point drift.
    private const val SCALE = 100.0
    const val MAX_TARGET = 10_000.0

    fun plates(unit: WeightUnit): List<Double> = when (unit) {
        WeightUnit.Kg -> listOf(25.0, 20.0, 15.0, 10.0, 5.0, 2.5, 1.25)
        WeightUnit.Lb -> listOf(45.0, 35.0, 25.0, 10.0, 5.0, 2.5)
    }

    /** The first bar is the default: 20 kg or 45 lb; 0 covers plate-loaded machines. */
    fun bars(unit: WeightUnit): List<Double> = when (unit) {
        WeightUnit.Kg -> listOf(20.0, 15.0, 10.0, 0.0)
        WeightUnit.Lb -> listOf(45.0, 35.0, 25.0, 0.0)
    }

    /** Greedy heaviest-first fill; each plate set is a multiple of its smallest plate, so greedy is optimal. */
    fun solve(target: Double, bar: Double, unit: WeightUnit, available: List<Double> = plates(unit)): PlateBreakdown {
        val set = available.filter { it > 0 && it <= MAX_TARGET }.sortedDescending()
        if (!target.isFinite() || target > MAX_TARGET || bar < 0 || target <= bar) {
            return PlateBreakdown(target, bar, unit, emptyList(), PlateBreakdown.Fit.BarOnly)
        }
        var side = floor((target - bar) / 2 * SCALE).toLong()
        val perSide = mutableListOf<Double>()
        for (plate in set) {
            val step = (plate * SCALE).roundToLong()
            if (step <= 0) continue
            while (side >= step) {
                perSide += plate
                side -= step
            }
        }
        val loaded = (bar * SCALE).roundToLong() + 2 * perSide.sumOf { (it * SCALE).roundToLong() }
        val left = (target * SCALE).roundToLong() - loaded
        val fit = if (left <= 0) PlateBreakdown.Fit.Exact else PlateBreakdown.Fit.Remainder(left / SCALE)
        return PlateBreakdown(target, bar, unit, perSide, fit)
    }

    /** Accepts a comma decimal separator. */
    fun parse(text: String): Double? =
        text.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 && it <= MAX_TARGET }

    fun note(breakdown: PlateBreakdown): String {
        val unit = breakdown.unit.label
        return when (val fit = breakdown.fit) {
            PlateBreakdown.Fit.Exact -> "Exact: ${quantity(breakdown.loaded)} $unit"
            is PlateBreakdown.Fit.Remainder -> "Loads ${quantity(breakdown.loaded)} $unit · ${quantity(fit.left)} $unit short"
            PlateBreakdown.Fit.BarOnly -> "Empty bar: ${quantity(breakdown.bar)} $unit"
        }
    }

    /** Where the calculator starts: the exercise's last logged weight, else the preferred unit. */
    fun seed(exercise: ExerciseRecord?, preferred: WeightUnit): Pair<Double?, WeightUnit> {
        exercise?.sets?.asReversed()?.forEach { set ->
            val body = set.body as? SetBodyView.Load ?: return@forEach
            val weight = body.weight
            if (set.warmup || weight == null || body.unit == SetUnitView.BODYWEIGHT) return@forEach
            return weight to if (body.unit == SetUnitView.LBS) WeightUnit.Lb else WeightUnit.Kg
        }
        return null to preferred
    }
}
