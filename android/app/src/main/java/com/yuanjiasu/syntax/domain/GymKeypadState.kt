package com.yuanjiasu.syntax.domain

internal enum class GymField(val title: String, val maxDigits: Int, val decimal: Boolean = false) {
    Weight("Weight", 7, true), Reps("Reps", 4), Distance("Distance", 7, true), Time("Time", 6);

    fun value(input: SetInput, mode: SetMode): String = when (this) {
        Weight -> input.first
        Distance -> input.distanceText(mode)
        Reps, Time -> input.second
    }

    fun display(input: SetInput, mode: SetMode, distance: DistanceUnit): String =
        if (this == Distance) input.stripDistanceUnit(mode).distanceText(mode).removeSuffix(distance.label)
        else value(input, mode)

    fun write(input: SetInput, mode: SetMode, value: String): SetInput = when (this) {
        Weight -> input.copy(first = value, firstEntered = true)
        Distance -> if (mode == SetMode.LoadedDistance) input.copy(distance = value)
            else input.copy(first = value, firstEntered = true)
        Reps, Time -> input.copy(second = value, secondEntered = true)
    }

    fun stepLabel(unit: WeightUnit, distance: DistanceUnit): String = when (this) {
        Weight -> quantity(unit.step)
        Reps -> "1"
        Distance -> "${quantity(distance.gymStep)}${distance.label}"
        Time -> "15s"
    }
}

internal val SetMode.gymFields: List<GymField>
    get() = when (this) {
        SetMode.Strength -> listOf(GymField.Weight, GymField.Reps)
        SetMode.Bodyweight -> listOf(GymField.Reps)
        SetMode.Timed -> listOf(GymField.Time)
        SetMode.Cardio -> listOf(GymField.Distance, GymField.Time)
        SetMode.LoadedDistance -> listOf(GymField.Weight, GymField.Distance, GymField.Time)
    }

internal enum class GymCommit { Next, Log, Disabled }

internal data class GymKeypadState(val field: GymField, val replaceOnDigit: Boolean = true) {
    fun commit(input: SetInput, mode: SetMode, unit: WeightUnit, distance: DistanceUnit): GymCommit {
        val nextRequired = when {
            mode == SetMode.Strength && field == GymField.Weight -> GymField.Reps
            mode == SetMode.LoadedDistance && field == GymField.Weight -> GymField.Distance
            else -> null
        }
        return when {
            nextRequired?.value(input, mode)?.isBlank() == true -> GymCommit.Next
            runCatching { input.spec(mode, unit, distance) }.isSuccess -> GymCommit.Log
            else -> GymCommit.Disabled
        }
    }

    fun digits(current: String, key: String): String {
        val base = if (replaceOnDigit) "" else numeric(current)
        if (key == ".") {
            if (!field.decimal || '.' in base || base.length >= field.maxDigits) return current
            return base.ifEmpty { "0" } + "."
        }
        if (key.isEmpty() || key.any { it !in '0'..'9' }) return current
        val result = base + key
        return if (field == GymField.Time) GymTimeFormatter.formatDigits(result)
            else limitDigits(result, field.maxDigits)
    }

    fun backspace(current: String): String {
        val remaining = numeric(current).dropLast(1)
        return if (field == GymField.Time) GymTimeFormatter.formatDigits(remaining) else remaining
    }

    fun step(current: String, direction: Int, unit: WeightUnit, distance: DistanceUnit): String {
        if (field == GymField.Time) {
            val seconds = durationSeconds(normalizeDuration(current)) ?: 0.0
            return GymTimeFormatter.clock((seconds.toLong() + 15 * direction).coerceIn(0, 359_999))
        }
        val amount = when (field) {
            GymField.Weight -> unit.step
            GymField.Reps -> 1.0
            GymField.Distance -> distance.gymStep
            GymField.Time -> error("Time uses seconds")
        }
        val currentValue = numeric(current).toDoubleOrNull()?.takeIf(Double::isFinite) ?: 0.0
        val max = if (field == GymField.Reps) 9_999.0 else 9_999_999.0
        return limitDigits(quantity((currentValue + direction * amount).coerceIn(0.0, max)), field.maxDigits)
            .trimEnd('.')
    }

    private fun numeric(current: String): String = if (field == GymField.Time) GymTimeFormatter.digits(current)
        else current.trim().replace(',', '.').takeWhile { it in '0'..'9' || it == '.' }

    private fun limitDigits(value: String, max: Int): String {
        val point = value.indexOf('.')
        return value.take(max + if (point in 0 until max) 1 else 0)
    }
}

private val DistanceUnit.gymStep get() = if (this == DistanceUnit.Metres) 5.0 else 0.5

internal object GymTimeFormatter {
    fun digits(current: String): String {
        val source = if (':' !in current) {
            durationSeconds(normalizeDuration(current))?.let { clock(it.toLong()) } ?: current
        } else current
        return significantDigits(source)
    }

    fun formatDigits(raw: String): String {
        val digits = significantDigits(raw).take(GymField.Time.maxDigits)
        if (digits.isEmpty()) return ""
        val padded = digits.padStart(3, '0')
        if (padded.length <= 4) return padded.dropLast(2) + ":" + padded.takeLast(2)
        return padded.dropLast(4) + ":" + padded.takeLast(4).take(2) + ":" + padded.takeLast(2)
    }

    fun clock(seconds: Long): String {
        val time = seconds.coerceAtLeast(0)
        return if (time < 3600) recordClock(time.toDouble()) else com.yuanjiasu.syntax.domain.clock(time)
    }

    private fun significantDigits(text: String): String {
        val digits = text.filter { it in '0'..'9' }
        return digits.trimStart('0').ifEmpty { if (digits.isEmpty()) "" else "0" }
    }
}
