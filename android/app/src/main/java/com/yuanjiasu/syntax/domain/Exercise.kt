package com.yuanjiasu.syntax.domain

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

enum class SetMode(val label: String, internal val trackingMode: String) {
    Strength("Weight × reps", "weight_reps"), Bodyweight("Bodyweight", "bodyweight"),
    Timed("Duration", "duration"), Cardio("Distance × time", "distance_duration"),
    LoadedDistance("Load × distance", "load_distance");

    val hasWeight get() = this == Strength || this == LoadedDistance
    val hasDistance get() = this == Cardio || this == LoadedDistance
    val hasTime get() = hasDistance || this == Timed
}

data class Exercise(
    val name: String,
    val mode: SetMode,
    val group: String = "",
    val equipment: String = "",
    val primary: List<String> = emptyList(),
    val secondary: List<String> = emptyList(),
    val illustration: String? = null,
    val custom: Boolean = false,
    val aliases: List<String> = emptyList(),
    val instructions: List<String> = emptyList(),
    val kind: ExerciseKind = ExerciseKind.Compound,
) {
    fun matches(query: String) = query.exerciseKey().split(' ').all { term ->
        (listOf(name, equipment, group) + aliases + primary + secondary).any { it.contains(term, true) }
    }

    fun matchedAlias(query: String): String? {
        val phrase = query.exerciseKey()
        if (phrase.isEmpty() || name.contains(phrase, ignoreCase = true)) return null
        val tokens = phrase.split(' ')
        return aliases.firstOrNull { it.exerciseKey() == phrase }
            ?: aliases.firstOrNull { alias -> tokens.all { alias.contains(it, ignoreCase = true) } }
    }

    companion object {
        fun defaultMode(name: String, fallback: SetMode = SetMode.Strength): SetMode {
            val key = name.exerciseKey()
            return if (carryExercises.any(key::contains)) SetMode.LoadedDistance else fallback
        }

        fun search(exercises: List<Exercise>, query: String): List<Exercise> {
            val exactName = query.exerciseKey()
            if (exactName.isEmpty()) return exercises
            val (exact, other) = exercises.filter { it.matches(query) }
                .partition { it.name.exerciseKey() == exactName }
            return exact + other
        }

        fun catalog(json: String): List<Exercise> =
            JSONObject(json).getJSONArray("exercises").objects().mapNotNull { fromJson(it, false) }

        fun custom(json: String): List<Exercise> {
            val raw = org.json.JSONTokener(json).nextValue()
            val rows = when (raw) {
                is JSONArray -> raw
                is JSONObject -> raw.optJSONArray("exercises")
                else -> null
            }
            return rows?.objects()?.mapNotNull { fromJson(it, true) }.orEmpty()
        }

        private fun fromJson(row: JSONObject, custom: Boolean): Exercise? {
            val name = row.optString("name").trim().takeIf(String::isNotEmpty) ?: return null
            val equipment = row.optJSONArray("equipment")?.strings()?.joinToString(", ")
                ?: row.optString("equipment")
            val primary = row.optJSONArray("primary")?.strings()
                ?: row.optJSONArray("primaryMuscles")?.strings()
                ?: listOfNotNull(row.optString("primaryMuscle").takeIf(String::isNotBlank))
            val secondary = row.optJSONArray("secondary")?.strings()
                ?: row.optJSONArray("secondaryMuscles")?.strings().orEmpty()
            val mode = when (row.optString("trackingMode").ifBlank { row.optString("type") }.lowercase(Locale.ROOT)) {
                "cardio", "distance_duration" -> SetMode.Cardio
                "timed", "duration" -> SetMode.Timed
                "load_distance" -> SetMode.LoadedDistance
                "bodyweight", "assisted_bodyweight" -> SetMode.Bodyweight
                "weight_reps", "weighted_bodyweight" -> SetMode.Strength
                else -> if (equipment.contains("bodyweight", true)) SetMode.Bodyweight else SetMode.Strength
            }
            val group = if (custom) {
                (primary + secondary).firstNotNullOfOrNull(MuscleGroup::from)?.token.orEmpty()
            } else row.optString("group").ifBlank { primary.firstOrNull().orEmpty() }
            val resolvedMode = if (custom && row.optString("trackingMode").isNotBlank()) mode else defaultMode(name, mode)
            return Exercise(name, resolvedMode, group, equipment, primary, secondary,
                (row.opt("illustration") as? String)?.takeIf(String::isNotBlank), custom,
                row.optJSONArray("aliases")?.strings().orEmpty(),
                row.optJSONArray("instructions")?.strings().orEmpty(),
                ExerciseKind.entries.firstOrNull { it.token == row.optString("type").lowercase(Locale.ROOT) }
                    ?: ExerciseKind.Compound)
        }
    }
}

internal fun JSONArray.objects(): List<JSONObject> =
    (0 until length()).mapNotNull(::optJSONObject)

internal fun JSONArray.strings(): List<String> = (0 until length()).map { getString(it) }

fun String.exerciseKey(): String = trim().lowercase(Locale.ROOT).replace(Regex("\\s+"), " ")
