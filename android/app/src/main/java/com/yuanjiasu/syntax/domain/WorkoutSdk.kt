package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.WorkoutCommand
import com.yuanjiasu.syntax.sdk.applyCommand
import com.yuanjiasu.syntax.sdk.HeadingEdit
import com.yuanjiasu.syntax.sdk.PlanView
import com.yuanjiasu.syntax.sdk.RoutineWrite
import com.yuanjiasu.syntax.sdk.editHeading
import com.yuanjiasu.syntax.sdk.readPlan
import com.yuanjiasu.syntax.sdk.writeRoutine
import com.yuanjiasu.syntax.sdk.parseDocument
import com.yuanjiasu.syntax.sdk.GoalsView
import com.yuanjiasu.syntax.sdk.ScheduleEntryRecord
import com.yuanjiasu.syntax.sdk.ScheduleView
import com.yuanjiasu.syntax.sdk.nextPlannedEntry
import com.yuanjiasu.syntax.sdk.readGoals
import com.yuanjiasu.syntax.sdk.readSchedule

interface WorkoutSdk {
    fun parse(text: String): DocumentView
    fun apply(text: String, command: WorkoutCommand): DocumentView
    fun heading(text: String, edit: HeadingEdit): DocumentView
    fun plan(text: String): PlanView
    fun routine(title: String, names: List<String>): RoutineWrite
    fun goals(text: String): GoalsView
    fun schedule(text: String): ScheduleView
    fun writeSchedule(entries: List<ScheduleEntryRecord>): String
    fun nextPlanned(text: String, onOrAfter: String): ScheduleEntryRecord?
}

object RustWorkoutSdk : WorkoutSdk {
    override fun parse(text: String): DocumentView = parseDocument(text)
    override fun apply(text: String, command: WorkoutCommand) = applyCommand(text, command).view
    override fun heading(text: String, edit: HeadingEdit) = editHeading(text, edit).view
    override fun plan(text: String) = readPlan(text)
    override fun routine(title: String, names: List<String>) = writeRoutine(title, names)
    override fun goals(text: String) = readGoals(text)
    override fun schedule(text: String) = readSchedule(text)
    override fun writeSchedule(entries: List<ScheduleEntryRecord>) =
        com.yuanjiasu.syntax.sdk.writeSchedule(entries)
    override fun nextPlanned(text: String, onOrAfter: String) = nextPlannedEntry(text, onOrAfter)
}

fun DocumentView.meta(key: String): String? = metadata.firstOrNull { it.key.equals(key, true) }?.value
