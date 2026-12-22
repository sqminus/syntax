package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.CardioLoadView
import com.yuanjiasu.syntax.sdk.MassUnitSpec
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetSpec
import com.yuanjiasu.syntax.sdk.SetUnitView
import java.util.UUID

data class SetInput(
    val id: String = UUID.randomUUID().toString(),
    val first: String = "",
    val second: String = "",
    val warmup: Boolean = false,
    val firstEntered: Boolean = false,
    val secondEntered: Boolean = false,
    val distance: String = "",
    val massUnit: WeightUnit? = null,
    val distanceUnit: DistanceUnit? = null,
    val rpe: Double? = null,
    val note: String? = null,
) {
    fun spec(mode: SetMode, unit: WeightUnit, distanceUnit: DistanceUnit = DistanceUnit.longDistance(unit)): SetSpec {
        val weight = when {
            mode == SetMode.Strength || mode == SetMode.LoadedDistance && first.isNotBlank() -> weightSpec()
            else -> null
        }
        val reps = if (mode.hasTime) null else repsSpec()
        val distance = distanceText(mode).takeIf { mode.hasDistance && it.isNotBlank() }
            ?.let { distanceSpec(mode, this.distanceUnit ?: distanceUnit) }
        val duration = when {
            mode == SetMode.Timed || mode.hasDistance && second.isNotBlank() -> durationSpec()
            mode == SetMode.LoadedDistance && weight != null -> "0:00"
            else -> null
        }
        if (mode.hasDistance) validateDistanceEntry(distance, duration, weight)
        return SetSpec(weight, (massUnit ?: unit).sdk.takeIf { weight != null }, mode == SetMode.Bodyweight, reps,
            rpe, warmup, note, duration, distance)
    }

    internal fun editedSpec(set: SetRecord, unit: WeightUnit): SetSpec {
        val original = from(set, unit)
        val exact = exactSpec(set)
        val mode = requireNotNull(set.mode())
        val distanceUnit = readDistance(original.distanceText(mode))?.let { reading ->
            DistanceUnit.entries.firstOrNull { it.label == reading.suffix }
        } ?: DistanceUnit.longDistance(unit)
        val weightChanged = mode.hasWeight && (first != original.first || massUnit != null && massUnit != unit)
        val weight = if (!weightChanged) exact.weight
            else if (mode == SetMode.LoadedDistance && first.isBlank()) null else weightSpec()
        val duration = when {
            !mode.hasTime -> null
            second != original.second && second.isNotBlank() -> durationSpec()
            second == original.second && original.second.isNotBlank() -> exact.duration
            mode == SetMode.LoadedDistance && weight != null -> "0:00"
            mode == SetMode.Timed -> durationSpec()
            else -> null
        }
        val distance = when {
            !mode.hasDistance || distanceText(mode).isBlank() -> null
            distanceText(mode) == original.distanceText(mode) -> exact.distance
            else -> distanceSpec(mode, distanceUnit)
        }
        if (mode.hasDistance) validateDistanceEntry(distance, duration, weight)
        return exact.copy(
            weight = weight,
            unit = if (weightChanged) (massUnit ?: unit).sdk.takeIf { weight != null } else exact.unit,
            reps = if (!mode.hasTime && second != original.second) repsSpec() else exact.reps,
            duration = duration,
            distance = distance,
            warmup = warmup,
        )
    }

    private fun validateDistanceEntry(distance: String?, duration: String?, weight: Double?) {
        require(distance != null || duration != null) { "Enter a distance or time." }
        require(weight == null || distance != null) { "Enter a distance for the load." }
    }

    private fun weightSpec(): Double =
        requireNotNull(first.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 }) {
            "Enter a weight of zero or more."
        }

    private fun repsSpec(): UInt =
        requireNotNull(second.trim().toUIntOrNull()?.takeIf { it > 0u }) { "Enter the number of reps." }

    private fun durationSpec(): String {
        val normalized = normalizeDuration(second)
        val seconds = durationSeconds(normalized)?.takeIf { it in 1.0..UInt.MAX_VALUE.toDouble() && it % 1 == 0.0 }
        requireNotNull(seconds) { "Enter a whole number of seconds or mm:ss." }
        if (durationToken.matches(normalized)) return normalized
        return if (':' in normalized) recordClock(seconds) else "${seconds.toLong()}s"
    }

    fun distanceText(mode: SetMode): String = if (mode == SetMode.LoadedDistance) distance else first

    internal fun distanceUnit(mode: SetMode, fallback: DistanceUnit): DistanceUnit {
        val suffix = readDistance(distanceText(mode))?.suffix
        return DistanceUnit.entries.firstOrNull { it.label == suffix } ?: distanceUnit ?: fallback
    }

    private fun distanceSpec(mode: SetMode, unit: DistanceUnit): String {
        val reading = readDistance(distanceText(mode), unit)
        require(reading != null && DistanceUnit.entries.any { it.label == reading.suffix }) {
            "Enter a distance in m, km or mi."
        }
        return reading.markdown
    }

    fun convertDistance(mode: SetMode, from: DistanceUnit?, to: DistanceUnit): SetInput {
        val reading = readDistance(distanceText(mode), from) ?: return this
        val display = reading.displayedIn(to)
        return withDistance(mode, display)
    }

    fun stripDistanceUnit(mode: SetMode): SetInput {
        val reading = readDistance(distanceText(mode)) ?: return this
        return withDistance(mode, reading.number)
    }

    private fun withDistance(mode: SetMode, display: String): SetInput =
        if (mode == SetMode.LoadedDistance) copy(distance = display) else copy(first = display)

    fun stepped(delta: Double) = copy(first = quantity(((first.replace(',', '.').toDoubleOrNull() ?: 0.0) + delta).coerceAtLeast(0.0)))

    companion object {
        private val durationToken = Regex("""\d+s|\d+:\d{2}(?::\d{2})?""")

        fun from(set: SetRecord, unit: WeightUnit): SetInput = when (val body = set.body) {
            is SetBodyView.Load -> SetInput(
                first = body.weight?.let { quantity(unit.display(WeightUnit.kilograms(it, body.unit))) }.orEmpty(),
                second = body.reps.toString(), warmup = set.warmup,
            )
            is SetBodyView.Cardio -> {
                val load = body.load
                if (load == null) SetInput(first = body.distance, second = body.duration, warmup = set.warmup)
                else SetInput(first = quantity(unit.display(load.kilograms)), second = body.split.orEmpty(),
                    distance = body.distance, warmup = set.warmup)
            }
            is SetBodyView.Timed -> SetInput(second = body.duration, warmup = set.warmup)
            is SetBodyView.Distance -> SetInput(first = body.distance, warmup = set.warmup)
            is SetBodyView.Labeled -> SetInput(warmup = set.warmup)
        }
    }
}

fun SetRecord.mode(): SetMode? = when (val body = body) {
    is SetBodyView.Load -> if (body.unit == SetUnitView.BODYWEIGHT) SetMode.Bodyweight else SetMode.Strength
    is SetBodyView.Timed -> SetMode.Timed
    is SetBodyView.Cardio -> if (body.load == null) SetMode.Cardio else SetMode.LoadedDistance
    is SetBodyView.Distance -> SetMode.Cardio
    is SetBodyView.Labeled -> null
}

fun SetRecord.label(unit: WeightUnit): String = when (val body = body) {
    is SetBodyView.Load -> body.weight?.let {
        "${quantity(unit.display(WeightUnit.kilograms(it, body.unit)))} ${unit.label} × ${body.reps}"
    } ?: "BW × ${body.reps}"
    is SetBodyView.Timed -> body.duration
    is SetBodyView.Distance -> body.distance
    is SetBodyView.Cardio -> listOfNotNull(
        body.load?.let { "${quantity(unit.display(it.kilograms))} ${unit.label}" }, body.distance, body.split,
    ).joinToString(" × ")
    is SetBodyView.Labeled -> "${body.label.name.lowercase().replaceFirstChar(Char::titlecase)} · ${body.value}"
}

fun exactSpec(set: SetRecord): SetSpec {
    val body = set.body
    val load = body as? SetBodyView.Load
    val cardio = body as? SetBodyView.Cardio
    require(body !is SetBodyView.Labeled) { "This set is read-only." }
    val unit = when (load?.unit) {
        SetUnitView.KG -> if (load.unitExplicit) MassUnitSpec.KG else null
        SetUnitView.LBS -> MassUnitSpec.LBS
        else -> cardio?.load?.unit
    }
    return SetSpec(load?.weight ?: cardio?.load?.weight, unit, load?.unit == SetUnitView.BODYWEIGHT,
        load?.reps, set.rpe, set.warmup, set.note,
        cardio?.duration ?: (body as? SetBodyView.Timed)?.duration,
        cardio?.distance ?: (body as? SetBodyView.Distance)?.distance)
}

internal val CardioLoadView.kilograms: Double
    get() = if (unit == MassUnitSpec.LBS) weight * WeightUnit.KG_PER_LB else weight

internal val SetBodyView.Cardio.split: String?
    get() = duration.takeUnless { load != null && durationSeconds(it) == 0.0 }

internal fun SetRecord.loggedDistanceUnit(): DistanceUnit? {
    val distance = when (val body = body) {
        is SetBodyView.Distance -> body.distance
        is SetBodyView.Cardio -> body.distance
        else -> return null
    }
    val suffix = readDistance(distance)?.suffix
    return DistanceUnit.entries.firstOrNull { it.label == suffix }
}
