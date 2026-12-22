package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.MassUnitSpec
import com.yuanjiasu.syntax.sdk.SetUnitView
import java.math.BigDecimal
import java.math.RoundingMode
import java.util.Locale
import kotlin.math.roundToLong

enum class WeightUnit(val label: String, val step: Double, val sdk: MassUnitSpec) {
    Kg("kg", 2.5, MassUnitSpec.KG), Lb("lb", 5.0, MassUnitSpec.LBS);

    fun display(kilograms: Double): Double = if (this == Kg) kilograms else kilograms / KG_PER_LB

    companion object {
        const val KG_PER_LB = 0.45359237
        fun kilograms(value: Double, unit: SetUnitView): Double =
            if (unit == SetUnitView.LBS) value * KG_PER_LB else value
    }
}

fun quantity(value: Double, precision: Int = 2): String =
    if (value.isFinite()) BigDecimal.valueOf(value).setScale(precision, RoundingMode.HALF_UP)
        .stripTrailingZeros().toPlainString() else "—"

fun clock(seconds: Long): String {
    val time = seconds.coerceAtLeast(0)
    return if (time >= 3600) String.format(Locale.ROOT, "%d:%02d:%02d", time / 3600, time / 60 % 60, time % 60)
    else String.format(Locale.ROOT, "%02d:%02d", time / 60, time % 60)
}

fun durationSeconds(input: String): Double? {
    val text = input.trim().lowercase(Locale.ROOT)
    if (':' in text) {
        val parts = text.split(':')
        if (parts.size !in 2..3) return null
        var total = 0.0
        for ((index, part) in parts.withIndex()) {
            val token = if (parts.size == 2 && index == 1) part.removeSuffix("s").removeSuffix("m") else part
            val value = token.toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 } ?: return null
            if (index > 0 && value >= 60) return null
            total = total * 60 + value
        }
        return total
    }
    return durationPattern.matchEntire(text)?.let { match ->
        val found = match.groupValues
        val numbers = found.drop(1).map { it.toDoubleOrNull() }
        if (numbers.all { it == null }) null
        else (numbers[0] ?: 0.0) * 3600 + (numbers[1] ?: 0.0) * 60 + (numbers[2] ?: 0.0)
    } ?: text.toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 }
}

private val durationPattern = Regex("(?:(\\d+(?:\\.\\d+)?)\\s*h(?:ours?)?\\s*)?(?:(\\d+(?:\\.\\d+)?)\\s*m(?:in(?:utes?)?)?\\s*)?(?:(\\d+(?:\\.\\d+)?)\\s*s(?:ec(?:onds?)?)?)?")
fun distanceMetres(input: String): Double? = readDistance(input)?.metres

fun pace(distance: String, duration: String): String? {
    val metres = distanceMetres(distance)?.takeIf { it > 0 } ?: return null
    val seconds = durationSeconds(normalizeDuration(duration))?.takeIf { it > 0 } ?: return null
    val mile = distance.endsWith("mi", true)
    return clock((seconds * (if (mile) 1609.344 else 1000.0) / metres).roundToLong()) +
        if (mile) " /mi" else " /km"
}

private val dottedTime = Regex("""\d+\.\d{2}(?:\.\d{2})?""")
private val wholeSeconds = Regex("""\d+""")

internal fun normalizeDuration(input: String): String {
    val text = input.trim()
    return when {
        dottedTime.matches(text) -> text.replace('.', ':')
        wholeSeconds.matches(text) -> "${text}s"
        else -> text
    }
}

internal fun recordClock(seconds: Double): String {
    val rounded = seconds.roundToLong()
    return String.format(Locale.ROOT, "%d:%02d", rounded / 60, rounded % 60)
}
