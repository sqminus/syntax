package com.yuanjiasu.syntax.domain

/** What the mid-workout records sheet shows for one exercise, catalog or ad hoc. */
data class ExerciseRecords(
    val sessions: Int,
    val best: SetPerformance?,
    val recent: List<ExerciseVisit>,
    val points: List<ProgressionPoint>,
    val metrics: List<ProgressionMetric>,
) {
    fun series(metric: ProgressionMetric): List<ProgressionPoint> = points.filter { it.value(metric) != null }

    fun breakthroughs(metric: ProgressionMetric): List<ProgressionBreakthrough> =
        ExerciseProgression.breakthroughs(series(metric), metric)

    companion object {
        const val RECENT_LIMIT = 5
        const val TIMELINE_LIMIT = 5

        /** [visits] are newest first, as [HistoryIndex.exercise] returns them. */
        fun of(visits: List<ExerciseVisit>, mode: SetMode): ExerciseRecords {
            val logged = visits.filter { it.sets.isNotEmpty() }
            val points = ExerciseProgression.points(logged)
            return ExerciseRecords(logged.size, bestSet(logged, mode), logged.take(RECENT_LIMIT), points,
                ExerciseProgression.availableMetrics(points))
        }
    }
}

internal fun bestSet(history: List<ExerciseVisit>, mode: SetMode): SetPerformance? {
    val kinds = when (mode) {
        SetMode.Strength -> listOf(SetPerformance.Kind.Strength, SetPerformance.Kind.Bodyweight)
        SetMode.Bodyweight -> listOf(SetPerformance.Kind.Bodyweight, SetPerformance.Kind.Strength)
        SetMode.Timed -> listOf(SetPerformance.Kind.Timed)
        SetMode.Cardio -> listOf(SetPerformance.Kind.Cardio, SetPerformance.Kind.Distance)
        SetMode.LoadedDistance -> listOf(SetPerformance.Kind.LoadedDistance, SetPerformance.Kind.Distance)
    }
    val performances = history.flatMap { visit -> visit.sets.mapNotNull(SetPerformance::from) }
        .groupBy { it.kind }
    return (kinds + SetPerformance.Kind.entries).firstNotNullOfOrNull { kind ->
        performances[kind]?.reduce { best, candidate -> if (candidate.beats(best)) candidate else best }
    }
}
