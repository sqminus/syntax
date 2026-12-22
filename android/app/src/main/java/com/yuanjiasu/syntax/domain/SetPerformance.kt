package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import kotlin.math.abs

sealed interface SetPerformance {
    enum class Kind(val title: String) {
        Strength("Best set"), Bodyweight("Max Reps"), Timed("Longest Hold"),
        Distance("Longest Distance"), LoadedDistance("Heaviest Load"), Cardio("Fastest Pace"),
    }

    data class Strength(val kg: Double, val reps: UInt) : SetPerformance {
        val estimatedKg get() = if (reps == 1u) kg else kg * (1 + reps.toDouble() / 30)

        fun estimate(unit: WeightUnit): String =
            "e1RM ${quantity(kotlin.math.round(unit.display(estimatedKg) * 2) / 2)} ${unit.label}"
    }
    data class Bodyweight(val reps: UInt) : SetPerformance
    data class Timed(val seconds: Double) : SetPerformance
    data class Distance(val text: String, val metres: Double) : SetPerformance
    data class LoadedDistance(val kg: Double, val distance: Distance) : SetPerformance
    data class Cardio(val distance: Distance, val seconds: Double) : SetPerformance {
        val pace get() = (seconds * 1000 / distance.metres).takeIf { distance.metres >= 100 && it.isFinite() }
    }

    val kind: Kind
        get() = when (this) {
            is Strength -> Kind.Strength
            is Bodyweight -> Kind.Bodyweight
            is Timed -> Kind.Timed
            is Distance -> Kind.Distance
            is LoadedDistance -> Kind.LoadedDistance
            is Cardio -> Kind.Cardio
        }

    val title get() = if (this is Cardio && pace == null) "Best Distance" else kind.title

    fun display(unit: WeightUnit): String = when (this) {
        is Strength -> "${weightText(kg, unit)} × $reps"
        is Bodyweight -> "BW × $reps"
        is Timed -> recordClock(seconds)
        is Distance -> text
        is LoadedDistance -> "${weightText(kg, unit)} × ${distance.text}"
        is Cardio -> {
            val result = "${distance.text} in ${recordClock(seconds)}"
            pace?.let { "${recordClock(it)}/km · $result" } ?: result
        }
    }

    fun beats(prior: SetPerformance): Boolean = when (this) {
        is Strength -> prior is Strength && betterLoad(kg, prior.kg, reps > prior.reps)
        is Bodyweight -> prior is Bodyweight && reps > prior.reps
        is Timed -> prior is Timed && seconds > prior.seconds
        is Distance -> prior is Distance && metres > prior.metres
        is LoadedDistance -> prior is LoadedDistance && betterLoad(kg, prior.kg, distance.metres > prior.distance.metres)
        is Cardio -> prior is Cardio && beatsCardio(prior)
    }

    companion object {
        fun from(set: SetRecord): SetPerformance? {
            if (set.warmup) return null
            return when (val body = set.body) {
                is SetBodyView.Load -> loadPerformance(body)
                is SetBodyView.Timed -> positiveSeconds(body.duration)?.let { Timed(it) }
                is SetBodyView.Distance -> positiveDistance(body.distance)
                is SetBodyView.Cardio -> cardioPerformance(body)
                is SetBodyView.Labeled -> null
            }
        }

        private fun loadPerformance(body: SetBodyView.Load): SetPerformance? {
            if (body.reps == 0u) return null
            if (body.unit == SetUnitView.BODYWEIGHT) return Bodyweight(body.reps)
            val kg = WeightUnit.kilograms(body.weight ?: 0.0, body.unit)
            return Strength(kg, body.reps).takeIf { kg.isFinite() && kg > 0 }
        }

        private fun cardioPerformance(body: SetBodyView.Cardio): SetPerformance? {
            val distance = positiveDistance(body.distance) ?: return null
            val kg = body.load?.kilograms
            if (kg != null && kg.isFinite() && kg > 0) return LoadedDistance(kg, distance)
            return positiveSeconds(body.duration)?.let { Cardio(distance, it) } ?: distance
        }

        private fun positiveDistance(text: String): Distance? =
            distanceMetres(text)?.takeIf { it > 0 }?.let { Distance(text, it) }

        private fun positiveSeconds(text: String): Double? =
            durationSeconds(text)?.takeIf { it.isFinite() && it > 0 }
    }
}

private fun weightText(kg: Double, unit: WeightUnit) = "${quantity(unit.display(kg))} ${unit.label}"

private fun betterLoad(kg: Double, best: Double, winsTie: Boolean): Boolean =
    if (abs(kg - best) > 1e-6) kg > best else winsTie

private fun SetPerformance.Cardio.beatsCardio(prior: SetPerformance.Cardio): Boolean {
    val currentPace = pace
    val priorPace = prior.pace
    return when {
        currentPace != null && priorPace != null -> priorPace - currentPace > 1e-6
        currentPace != null -> true
        priorPace != null -> false
        distance.metres == prior.distance.metres -> seconds < prior.seconds
        else -> distance.metres > prior.distance.metres
    }
}
