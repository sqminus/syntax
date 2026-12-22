package com.yuanjiasu.syntax.domain

import java.math.BigDecimal
import java.math.MathContext
import java.util.Locale

enum class DistanceUnit(val label: String, val metres: Double) {
    Metres("m", 1.0), Kilometres("km", 1000.0), Miles("mi", 1609.344);

    val header get() = "DIST ($label)"

    fun toggled(weightUnit: WeightUnit): DistanceUnit =
        if (this == Metres) longDistance(weightUnit) else Metres

    companion object {
        fun longDistance(weightUnit: WeightUnit): DistanceUnit =
            if (weightUnit == WeightUnit.Lb) Miles else Kilometres

        fun forExercise(name: String, weightUnit: WeightUnit): DistanceUnit {
            val key = name.exerciseKey()
            return if (carryExercises.any(key::contains) || metreExercises.any(key::contains)) Metres
            else longDistance(weightUnit)
        }
    }
}

internal val carryExercises = listOf(
    "sled push", "sled pull", "sled drag", "farmers carry", "farmer's carry", "farmer carry",
    "farmer's walk", "farmer walk", "sandbag lunges", "sandbag walking lunge", "yoke carry",
    "yoke walk", "prowler push", "prowler sprint",
)

private val metreExercises = listOf(
    "prowler", "rowing", "rowerg", "skierg", "ski erg", "burpee broad jump", "burpee long jump",
    "wall ball", "swimming", "swim", "shuttle", "sprint",
)

private val distanceInput = Regex("""(\d+(?:\.\d+)?|\.\d+)\s*(km|mi|miles?|m|meters?|yd|ft)?""", RegexOption.IGNORE_CASE)

internal data class DistanceReading(val number: String, val suffix: String, val scale: Double) {
    val metres get() = number.toDouble() * scale
    val markdown get() = number + suffix

    fun displayedIn(unit: DistanceUnit): String =
        if (suffix == unit.label) number else BigDecimal.valueOf(metres / unit.metres)
            .round(MathContext(8)).stripTrailingZeros().toPlainString()
}

internal fun readDistance(text: String, default: DistanceUnit? = null): DistanceReading? {
    val match = distanceInput.matchEntire(text.trim().replace(',', '.')) ?: return null
    val number = match.groupValues[1].let { if (it.startsWith('.')) "0$it" else it }
    val suffix = when (val explicit = match.groupValues[2].lowercase(Locale.ROOT)) {
        "mile", "miles" -> "mi"
        "meter", "meters" -> "m"
        "" -> default?.label ?: return null
        else -> explicit
    }
    val scale = when (suffix) {
        "yd" -> 0.9144
        "ft" -> 0.3048
        else -> DistanceUnit.entries.first { it.label == suffix }.metres
    }
    return DistanceReading(number, suffix, scale).takeIf { it.metres.isFinite() }
}
