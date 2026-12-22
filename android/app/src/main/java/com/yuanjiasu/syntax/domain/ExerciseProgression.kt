package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.SetRecord
import java.text.NumberFormat
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.abs
import kotlin.math.round

enum class ProgressionMetric(val title: String) {
    EstimatedOneRepMax("e1RM"), MaxWeight("Max Weight"), Volume("Volume"),
    MaxReps("Max Reps"), TotalReps("Total Reps"), Duration("Duration"), Distance("Distance"),
    HeaviestLoad("Heaviest Load"), Pace("Pace");

    val isWeight get() = this == EstimatedOneRepMax || this == MaxWeight || this == Volume || this == HeaviestLoad

    fun improves(value: Double, prior: Double): Boolean =
        (if (this == Pace) prior - value else value - prior) > 1e-6

    val headline: String
        get() = when (this) {
            Volume -> "Best session volume"
            Pace -> "Fastest Pace"
            MaxReps, MaxWeight, HeaviestLoad -> title
            else -> "Best $title"
        }
}

data class ProgressionValue(val amount: Double, val performance: SetPerformance? = null) {
    fun improves(prior: ProgressionValue, metric: ProgressionMetric): Boolean {
        if (metric == ProgressionMetric.HeaviestLoad && performance != null && prior.performance != null) {
            return performance.beats(prior.performance)
        }
        if (metric == ProgressionMetric.Distance && amount == prior.amount &&
            performance is SetPerformance.Cardio && prior.performance is SetPerformance.Cardio) {
            return performance.seconds < prior.performance.seconds
        }
        return metric.improves(amount, prior.amount)
    }
}

data class ProgressionPoint(
    val date: LocalDate, val path: String, val metrics: Map<ProgressionMetric, ProgressionValue>, val order: Int = 0,
) {
    val id get() = "$date|$path|$order"
    fun value(metric: ProgressionMetric): Double? = metrics[metric]?.amount
}

/** A session that beat every earlier one on a metric; the first session sets the baseline. */
data class ProgressionBreakthrough(val point: ProgressionPoint, val value: Double, val delta: Double?)

object ExerciseProgression {
    fun points(visits: List<ExerciseVisit>): List<ProgressionPoint> =
        visits.mapNotNull { visit ->
            val date = visit.workout.date ?: return@mapNotNull null
            point(visit.sets, date, visit.workout.path)
        }.sortedBy { it.date }.mapIndexed { order, point -> point.copy(order = order) }

    fun point(sets: List<SetRecord>, date: LocalDate, path: String): ProgressionPoint? {
        val metrics = mutableMapOf<ProgressionMetric, ProgressionValue>()
        sets.mapNotNull(SetPerformance::from).forEach { add(it, metrics) }
        return metrics.takeIf { it.isNotEmpty() }?.let { ProgressionPoint(date, path, it) }
    }

    fun availableMetrics(points: List<ProgressionPoint>): List<ProgressionMetric> {
        val found = points.flatMap { it.metrics.keys }.toSet()
        return ProgressionMetric.entries.filter { it in found }
    }

    fun breakthroughs(points: List<ProgressionPoint>, metric: ProgressionMetric): List<ProgressionBreakthrough> {
        var best: ProgressionValue? = null
        return points.mapNotNull { point ->
            val value = point.metrics[metric] ?: return@mapNotNull null
            val prior = best
            if (prior != null && !value.improves(prior, metric)) return@mapNotNull null
            best = value
            ProgressionBreakthrough(point, value.amount, prior?.let { value.amount - it.amount })
        }
    }

    /** The point whose date sits closest to [fraction] (0..1) of the series' date span. */
    fun nearest(points: List<ProgressionPoint>, fraction: Float): ProgressionPoint? {
        val first = points.firstOrNull() ?: return null
        val span = ChronoUnit.DAYS.between(first.date, points.last().date).toDouble()
        if (span <= 0) return points[round(fraction.coerceIn(0f, 1f) * (points.size - 1)).toInt()]
        val target = fraction.coerceIn(0f, 1f) * span
        return points.minBy { abs(ChronoUnit.DAYS.between(first.date, it.date) - target) }
    }

    private fun add(performance: SetPerformance, metrics: MutableMap<ProgressionMetric, ProgressionValue>) {
        fun best(metric: ProgressionMetric, amount: Double) {
            val value = ProgressionValue(amount, performance)
            val prior = metrics[metric]
            if (prior != null) {
                val wins = if (metric == ProgressionMetric.MaxWeight && prior.performance != null) {
                    performance.beats(prior.performance)
                } else value.improves(prior, metric)
                if (!wins) return
            }
            metrics[metric] = value
        }
        fun sum(metric: ProgressionMetric, amount: Double) {
            metrics[metric] = ProgressionValue((metrics[metric]?.amount ?: 0.0) + amount)
        }
        when (performance) {
            is SetPerformance.Strength -> {
                best(ProgressionMetric.EstimatedOneRepMax, performance.estimatedKg)
                best(ProgressionMetric.MaxWeight, performance.kg)
                sum(ProgressionMetric.Volume, performance.kg * performance.reps.toDouble())
            }
            is SetPerformance.Bodyweight -> {
                best(ProgressionMetric.MaxReps, performance.reps.toDouble())
                sum(ProgressionMetric.TotalReps, performance.reps.toDouble())
            }
            is SetPerformance.Timed -> best(ProgressionMetric.Duration, performance.seconds)
            is SetPerformance.Distance -> best(ProgressionMetric.Distance, performance.metres)
            is SetPerformance.Cardio -> {
                best(ProgressionMetric.Distance, performance.distance.metres)
                performance.pace?.let { best(ProgressionMetric.Pace, it) }
            }
            is SetPerformance.LoadedDistance -> best(ProgressionMetric.HeaviestLoad, performance.kg)
        }
    }
}

object ProgressionText {
    fun chartValue(amount: Double, metric: ProgressionMetric, unit: WeightUnit): Double =
        if (metric.isWeight) unit.display(amount) else amount

    fun value(amount: Double, metric: ProgressionMetric, unit: WeightUnit): String {
        val shown = chartValue(amount, metric, unit)
        return when (metric) {
            ProgressionMetric.EstimatedOneRepMax, ProgressionMetric.MaxWeight, ProgressionMetric.HeaviestLoad ->
                "${quantity(round(shown * 10) / 10)} ${unit.label}"
            ProgressionMetric.Volume -> "${grouped(round(shown))} ${unit.label}"
            ProgressionMetric.MaxReps, ProgressionMetric.TotalReps -> "${grouped(amount)} reps"
            ProgressionMetric.Duration -> recordClock(amount)
            ProgressionMetric.Distance -> "${grouped(amount)} m"
            ProgressionMetric.Pace -> "${recordClock(amount)}/km"
        }
    }

    fun delta(amount: Double, metric: ProgressionMetric, unit: WeightUnit): String {
        if (amount == 0.0 && metric == ProgressionMetric.HeaviestLoad) return "Farther"
        if (amount == 0.0 && metric == ProgressionMetric.Distance) return "Faster"
        return (if (amount < 0) "−" else "+") + value(abs(amount), metric, unit)
    }

    fun axisUnit(metric: ProgressionMetric, unit: WeightUnit): String = when (metric) {
        ProgressionMetric.EstimatedOneRepMax, ProgressionMetric.MaxWeight, ProgressionMetric.Volume,
        ProgressionMetric.HeaviestLoad -> unit.label
        ProgressionMetric.MaxReps, ProgressionMetric.TotalReps -> "reps"
        ProgressionMetric.Duration -> "min:sec"
        ProgressionMetric.Distance -> "m"
        ProgressionMetric.Pace -> "min/km"
    }

    fun headline(metric: ProgressionMetric, sessions: Int): String =
        "${metric.headline} · $sessions ${if (sessions == 1) "session" else "sessions"}"

    private fun grouped(value: Double): String =
        NumberFormat.getNumberInstance(Locale.getDefault()).apply { maximumFractionDigits = 2 }.format(value)
}
