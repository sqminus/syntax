package com.yuanjiasu.syntax.domain

import java.time.format.DateTimeFormatter

internal data class WorkoutReceipt(
    val title: String,
    val date: String,
    val stats: List<Pair<String, String>>,
    val exercises: List<Pair<String, String>>,
    val records: List<Pair<String, String>>,
    val moreExercises: Int,
    val moreRecords: Int,
) {
    companion object {
        private const val rowLimit = 6

        fun from(entry: WorkoutEntry, records: List<PersonalRecord>, unit: WeightUnit): WorkoutReceipt {
            val totals = entry.stats
            val exercises = entry.document.exercises
            return WorkoutReceipt(
                title = entry.title.ifBlank { "Workout" },
                date = entry.date?.format(DateTimeFormatter.ofPattern("EEE, d MMM uuuu")) ?: "Date unavailable",
                stats = buildList {
                    add("Duration" to (entry.duration?.let { clock(it.toLong()) } ?: "—"))
                    add("Sets" to totals.sets.toString())
                    add("Volume" to volumeText(totals.volumeKg, unit))
                    if (totals.distanceM > 0) add("Distance" to distanceText(totals.distanceM, unit))
                },
                exercises = exercises.take(rowLimit).map { exercise ->
                    val count = exercise.sets.count { !it.warmup }
                    exercise.name to counted(count, "set")
                },
                records = records.take(rowLimit).map { it.exercise to it.performance.display(unit) },
                moreExercises = (exercises.size - rowLimit).coerceAtLeast(0),
                moreRecords = (records.size - rowLimit).coerceAtLeast(0),
            )
        }
    }
}

internal fun volumeText(kg: Double, unit: WeightUnit): String = "${quantity(unit.display(kg))} ${unit.label}"

internal fun distanceText(metres: Double, unit: WeightUnit): String {
    val distUnit = DistanceUnit.longDistance(unit)
    return "${quantity(metres / distUnit.metres)} ${distUnit.label}"
}

internal fun counted(count: Int, noun: String): String = "$count $noun${if (count == 1) "" else "s"}"
