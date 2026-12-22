package com.yuanjiasu.syntax.domain

internal data class TimedSet(
    val workoutId: String,
    val exerciseId: String,
    val rowId: String,
    val exerciseName: String,
    val targetSeconds: Long?,
) {
    fun exerciseIndex(workout: ActiveWorkout?): Int? {
        if (workout?.id != workoutId || workout.finishAt != null) return null
        return workout.exercises.indexOfFirst { exercise ->
            exercise.id == exerciseId && exercise.mode == SetMode.Timed && exercise.rows.any { it.id == rowId }
        }.takeIf { it >= 0 }
    }
}

internal sealed interface SetTimerState {
    val set: TimedSet
    val keepScreenOn: Boolean get() = this !is Paused

    data class GetReady(override val set: TimedSet, val deadlineMs: Long) : SetTimerState {
        fun remaining(nowMs: Long): Long = ((deadlineMs - nowMs + 999) / 1000).coerceAtLeast(0)
    }

    data class Running(override val set: TimedSet, val startMs: Long) : SetTimerState
    data class Paused(override val set: TimedSet, val elapsedMs: Long) : SetTimerState

    fun at(nowMs: Long): SetTimerState = when (this) {
        is GetReady -> if (nowMs >= deadlineMs) Running(set, deadlineMs) else this
        is Running, is Paused -> this
    }

    fun skip(nowMs: Long): SetTimerState =
        if (this is GetReady) Running(set, minOf(nowMs, deadlineMs)) else this

    fun togglePause(nowMs: Long): SetTimerState = when (val phase = at(nowMs)) {
        is GetReady -> phase
        is Running -> Paused(set, phase.elapsedMs(nowMs))
        is Paused -> Running(set, nowMs - phase.elapsedMs)
    }

    fun elapsedSeconds(nowMs: Long): Long = at(nowMs).elapsedMs(nowMs) / 1000

    fun stopAndLog(nowMs: Long): SetTimerResult? =
        elapsedSeconds(nowMs).takeIf { it > 0 }?.let { SetTimerResult(set, it) }

    fun display(nowMs: Long): String = when (val phase = at(nowMs)) {
        is GetReady -> phase.remaining(nowMs).toString()
        else -> {
            val seconds = phase.elapsedSeconds(nowMs)
            val target = set.targetSeconds
            if (target != null && seconds >= target) "+${GymTimeFormatter.clock(seconds - target)}"
            else GymTimeFormatter.clock(seconds)
        }
    }

    private fun elapsedMs(nowMs: Long): Long = when (this) {
        is GetReady -> 0
        is Running -> (nowMs - startMs).coerceAtLeast(0)
        is Paused -> elapsedMs
    }

    companion object {
        fun start(set: TimedSet, nowMs: Long): SetTimerState = GetReady(set, nowMs + 3_000)
    }
}

internal data class SetTimerResult(val set: TimedSet, val seconds: Long) {
    fun applyTo(input: SetInput): SetInput = input.copy(second = recordClock(seconds.toDouble()), secondEntered = true)
}
