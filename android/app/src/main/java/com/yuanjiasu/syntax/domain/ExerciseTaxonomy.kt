package com.yuanjiasu.syntax.domain

enum class ExerciseKind(val token: String) {
    Compound("compound"), Isolation("isolation"), Cardio("cardio"), Timed("timed");

    internal val defaultMode get() = when (this) {
        Compound, Isolation -> SetMode.Strength
        Cardio -> SetMode.Cardio
        Timed -> SetMode.Timed
    }

    internal fun acceptsPrimaryMuscles(primary: List<String>): Boolean = when (this) {
        Compound, Isolation -> primary.any { MuscleGroup.from(it) != null }
        Cardio, Timed -> true
    }
}

internal enum class MuscleGroup(val muscles: Set<String>) {
    Chest(setOf("chest", "pecs")),
    Back(setOf("back", "lats", "traps", "upper-back", "lower-back", "neck")),
    Shoulders(setOf("shoulders", "delts", "front-delts", "side-delts", "rear-delts")),
    Legs(setOf("legs", "quads", "hamstrings", "glutes", "calves", "adductors", "abductors", "hip-flexors")),
    Arms(setOf("arms", "biceps", "triceps", "forearms")),
    Core(setOf("core", "abs", "abdominals", "obliques"));

    val token get() = name.exerciseKey()

    companion object {
        fun from(value: String): MuscleGroup? =
            entries.firstOrNull { value.taxonomyToken() in it.muscles }
    }
}

internal data class CustomExerciseDraft(
    val name: String,
    val kind: ExerciseKind,
    val mode: SetMode,
    val primary: List<String>,
    val secondary: List<String>,
    val equipment: List<String>,
    val instructions: List<String>,
)

internal fun String.taxonomyLabel() = replace('-', ' ').replaceFirstChar(Char::titlecase)

internal fun String.taxonomyToken() = exerciseKey().replace(Regex("[ _-]+"), "-")
