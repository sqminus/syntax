package com.yuanjiasu.syntax.domain

internal data class SetPrescription(val count: Int, val measure: Measure) {
    sealed interface Measure {
        data class Reps(val amount: UInt, val load: Load?) : Measure
        data class Distance(val reading: DistanceReading, val kilograms: Double?) : Measure
        data class Timed(val seconds: Double) : Measure
    }

    sealed interface Load {
        data object Bodyweight : Load
        data class Weight(val kilograms: Double) : Load
    }

    fun exerciseMode(fallback: SetMode): SetMode = when (measure) {
        is Measure.Reps -> when (measure.load) {
            Load.Bodyweight -> SetMode.Bodyweight
            is Load.Weight -> SetMode.Strength
            null -> fallback
        }
        is Measure.Distance -> if (measure.kilograms == null) SetMode.Cardio else SetMode.LoadedDistance
        is Measure.Timed -> SetMode.Timed
    }

    val distanceUnit: DistanceUnit?
        get() = (measure as? Measure.Distance)?.reading?.suffix?.let { suffix ->
            DistanceUnit.entries.firstOrNull { it.label == suffix }
        }

    fun input(unit: WeightUnit): SetInput = when (measure) {
        is Measure.Reps -> SetInput(
            first = (measure.load as? Load.Weight)?.let { quantity(unit.display(it.kilograms)) }.orEmpty(),
            second = measure.amount.toString(),
        )
        is Measure.Distance -> measure.kilograms?.let {
            SetInput(first = quantity(unit.display(it)), distance = measure.reading.number)
        } ?: SetInput(first = measure.reading.number)
        is Measure.Timed -> SetInput(second = recordClock(measure.seconds))
    }

    companion object {
        private val prefix = Regex("""^(?:(\d+)\s*[x×]\s*|r[1-9]\d*:\s*)""", RegexOption.IGNORE_CASE)
        private const val number = """(?:\d+(?:\.\d+)?|\.\d+)"""
        private const val detail = """(?:(?:\s+|[,;·|@]).*)?"""
        private val distance = Regex(
            """($number\s*(?:km|mi|m))(?:\s*@\s*($number)\s*(kg|lbs?)\b)?$detail""",
            RegexOption.IGNORE_CASE,
        )
        private val timed = Regex("""(\d+s|\d+[:.]\d{2}(?::\d{2})?)$detail""", RegexOption.IGNORE_CASE)
        private val reps = Regex(
            """(\d+)(?:\s*[-–]\s*(\d+))?(?:\s*@\s*(?:(bw)|($number)\s*(kg|lbs?)\b))?$detail""",
            RegexOption.IGNORE_CASE,
        )

        fun parse(text: String): SetPrescription? {
            val source = text.trim()
            val start = prefix.find(source) ?: return null
            val count = start.groups[1]?.let { it.value.toIntOrNull() ?: return null } ?: 1
            if (count <= 0) return null
            val value = source.substring(start.range.last + 1)
            val measure = parseDistanceOrTime(value)
                ?: if (start.groups[1] != null) parseReps(value) else null
            return measure?.let { SetPrescription(count, it) }
        }

        private fun parseDistanceOrTime(value: String): Measure? {
            distance.matchEntire(value)?.let { match ->
                val reading = readDistance(match.groupValues[1])?.takeIf { it.metres > 0 } ?: return null
                val weight = match.groups[2]?.let { mass(it.value, match.groupValues[3]) ?: return null }
                return Measure.Distance(reading, weight)
            }
            val time = timed.matchEntire(value) ?: return null
            return durationSeconds(normalizeDuration(time.groupValues[1]))
                ?.takeIf { it in 1.0..UInt.MAX_VALUE.toDouble() }?.let { Measure.Timed(it) }
        }

        private fun parseReps(value: String): Measure.Reps? {
            val match = reps.matchEntire(value) ?: return null
            val first = match.groupValues[1].toUIntOrNull()?.takeIf { it > 0u } ?: return null
            val max = match.groups[2]
            if (max != null && (max.value.toUIntOrNull() ?: 0u) < first) return null
            val load = when {
                match.groups[3] != null -> Load.Bodyweight
                match.groups[4] != null ->
                    Load.Weight(mass(match.groupValues[4], match.groupValues[5]) ?: return null)
                else -> null
            }
            return Measure.Reps(first, load)
        }

        private fun mass(value: String, unit: String): Double? =
            value.toDoubleOrNull()?.takeIf { it.isFinite() }?.let {
                if (unit.equals("kg", true)) it else it * WeightUnit.KG_PER_LB
            }
    }
}
