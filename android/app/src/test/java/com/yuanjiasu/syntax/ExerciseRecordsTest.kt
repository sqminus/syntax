package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ExerciseRecords
import com.yuanjiasu.syntax.domain.ExerciseVisit
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.SetPerformance
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.HeadingView
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ExerciseRecordsTest {
    private fun load(kg: Double, reps: UInt) =
        SetRecord(0u, "", false, null, null, SetBodyView.Load(kg, SetUnitView.KG, true, reps))

    private fun visit(day: String, vararg sets: SetRecord): ExerciseVisit {
        val document = DocumentView("", EditabilityView.EDITABLE, emptyList(), HeadingView(day, "W"), emptyList(), emptyList())
        return ExerciseVisit(WorkoutEntry("workouts/$day.workout.md", document, day), sets.toList())
    }

    @Test fun summarisesBestProgressionAndRecentSessions() {
        val visits = listOf(
            visit("2026-11-20", load(80.0, 5u)),
            visit("2026-11-14", load(70.0, 5u)),
            visit("2026-11-12"),
            visit("2026-11-10", load(60.0, 5u)),
        )
        val records = ExerciseRecords.of(visits, SetMode.Strength)
        assertEquals(3, records.sessions)
        assertEquals(80.0, (records.best as SetPerformance.Strength).kg, 1e-9)
        assertEquals(listOf("2026-11-20", "2026-11-14", "2026-11-10"), records.recent.map { it.workout.date.toString() })
        assertEquals(3, records.points.size)
        val metric = records.metrics.first()
        assertEquals(3, records.breakthroughs(metric).size)
        assertEquals("2026-11-20", records.breakthroughs(metric).last().point.date.toString())
    }

    @Test fun capsRecentSessions() {
        val visits = (10..17).reversed().map { visit("2026-11-$it", load(50.0 + it, 5u)) }
        val records = ExerciseRecords.of(visits, SetMode.Strength)
        assertEquals(8, records.sessions)
        assertEquals(ExerciseRecords.RECENT_LIMIT, records.recent.size)
        assertEquals(8, records.points.size)
    }

    @Test fun unloggedExerciseIsEmpty() {
        val records = ExerciseRecords.of(emptyList(), SetMode.Strength)
        assertEquals(0, records.sessions)
        assertNull(records.best)
        assertTrue(records.recent.isEmpty())
        assertTrue(records.metrics.isEmpty())
    }
}
