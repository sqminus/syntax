package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.GoalRecord
import com.yuanjiasu.syntax.sdk.GoalStatusView
import com.yuanjiasu.syntax.sdk.ScheduleEntryRecord
import com.yuanjiasu.syntax.sdk.ScheduleStatusView
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** Planned sessions and active goal deadlines on one calendar day. */
data class PlanningDay(
    val planned: List<ScheduleEntryRecord> = emptyList(),
    val goals: List<GoalRecord> = emptyList(),
) {
    val isEmpty get() = planned.isEmpty() && goals.isEmpty()
}

/** The training plan in `<vault>/schedule.md` and `<vault>/goals.md`. */
data class VaultPlanning(
    val schedule: List<ScheduleEntryRecord> = emptyList(),
    val goals: List<GoalRecord> = emptyList(),
) {
    val activeGoals get() = goals.filter { it.status == GoalStatusView.ACTIVE }

    fun goal(id: String?): GoalRecord? = id?.takeIf { it.isNotEmpty() }?.let { wanted -> goals.firstOrNull { it.id == wanted } }

    val days: Map<LocalDate, PlanningDay> by lazy {
        val result = mutableMapOf<LocalDate, PlanningDay>()
        for (entry in schedule) {
            if (entry.status != ScheduleStatusView.PLANNED) continue
            val day = entry.date.toLocalDateOrNull() ?: continue
            val current = result[day] ?: PlanningDay()
            result[day] = current.copy(planned = current.planned + entry)
        }
        for (goal in activeGoals) {
            val day = goal.targetDate?.toLocalDateOrNull() ?: continue
            val current = result[day] ?: PlanningDay()
            result[day] = current.copy(goals = current.goals + goal)
        }
        result
    }

    val latestDay: LocalDate? get() = days.keys.maxOrNull()

    companion object {
        const val SCHEDULE = "schedule.md"
        const val GOALS = "goals.md"

        /** An absent file is an empty string, so it reads as an empty list. */
        fun parse(scheduleMarkdown: String, goalsMarkdown: String, sdk: WorkoutSdk) =
            VaultPlanning(sdk.schedule(scheduleMarkdown).entries, sdk.goals(goalsMarkdown).goals)

        /** The rewritten `schedule.md`, or null when nothing on [date] is planned or the file has errors. */
        fun markCompleted(markdown: String, date: String, sdk: WorkoutSdk): String? {
            val view = sdk.schedule(markdown)
            if (view.errors.isNotEmpty() || view.warnings.isNotEmpty()) return null
            val index = view.entries.indexOfFirst { it.date == date && it.status == ScheduleStatusView.PLANNED }
            if (index < 0) return null
            val entries = view.entries.toMutableList()
            entries[index] = entries[index].copy(status = ScheduleStatusView.COMPLETED)
            return sdk.writeSchedule(entries)
        }
    }
}

/** What one calendar cell shows: a logged workout, a planned session, a goal deadline. */
data class CalendarDayState(val completed: Boolean, val planned: Boolean, val goalDeadline: Boolean) {
    val hasPlan get() = planned || goalDeadline
}

fun VaultPlanning.dayState(date: LocalDate, workoutsByDay: Map<LocalDate, List<*>>): CalendarDayState {
    val plan = days[date]
    return CalendarDayState(
        completed = !workoutsByDay[date].isNullOrEmpty(),
        planned = plan?.planned?.isNotEmpty() == true,
        goalDeadline = plan?.goals?.isNotEmpty() == true,
    )
}

/** `Today`, `Tomorrow`, `Yesterday` or `3d overdue` for an Up Next date; any other date as written. */
fun scheduledLabel(raw: String, today: LocalDate): String {
    val date = raw.trim().toLocalDateOrNull() ?: return raw
    return when (val delta = ChronoUnit.DAYS.between(today, date)) {
        0L -> "Today"
        1L -> "Tomorrow"
        -1L -> "Yesterday"
        else -> if (delta < -1) "${-delta}d overdue" else raw
    }
}

private fun String.toLocalDateOrNull(): LocalDate? = VaultDay.parse(this)
