package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ExerciseProgression
import com.yuanjiasu.syntax.domain.ExerciseVisit
import com.yuanjiasu.syntax.domain.ProgressionMetric
import com.yuanjiasu.syntax.domain.ProgressionText
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.HeadingView
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ExerciseProgressionTest {
    private fun load(kg: Double, reps: UInt, warmup: Boolean = false, unit: SetUnitView = SetUnitView.KG) =
        SetRecord(0u, "", warmup, null, null, SetBodyView.Load(kg, unit, true, reps))
    private fun bodyweight(reps: UInt) = SetRecord(0u, "", false, null, null,
        SetBodyView.Load(null, SetUnitView.BODYWEIGHT, false, reps))
    private fun run(distance: String, time: String) = SetRecord(0u, "", false, null, null,
        SetBodyView.Cardio(distance, time, null))

    private fun visit(day: String, vararg sets: SetRecord): ExerciseVisit {
        val document = DocumentView("", EditabilityView.EDITABLE, emptyList(), HeadingView(day, "W"), emptyList(), emptyList())
        return ExerciseVisit(WorkoutEntry("workouts/$day.workout.md", document, day), sets.toList())
    }

    @Test fun strengthPointsCarryBestSetsAndSessionVolumeInDateOrder() {
        val points = ExerciseProgression.points(listOf(
            visit("2026-03-08", load(100.0, 5u), load(90.0, 8u)),
            visit("2026-03-01", load(40.0, 10u, warmup = true), load(95.0, 5u)),
        ))
        assertEquals(listOf("2026-03-01", "2026-03-08"), points.map { it.date.toString() })
        val latest = points.last()
        assertEquals(100.0, latest.value(ProgressionMetric.MaxWeight)!!, 1e-9)
        assertEquals(100.0 * 5 + 90.0 * 8, latest.value(ProgressionMetric.Volume)!!, 1e-9)
        assertEquals(100.0 * (1 + 5.0 / 30), latest.value(ProgressionMetric.EstimatedOneRepMax)!!, 1e-9)
        assertEquals(95.0 * 5, points.first().value(ProgressionMetric.Volume)!!, 1e-9)
        assertEquals(listOf(ProgressionMetric.EstimatedOneRepMax, ProgressionMetric.MaxWeight, ProgressionMetric.Volume),
            ExerciseProgression.availableMetrics(points))
    }

    @Test fun maxWeightPrefersMoreRepsAtTheSameLoadAndMixesUnits() {
        val point = ExerciseProgression.point(listOf(load(100.0, 3u), load(100.0, 5u), load(200.0, 1u, unit = SetUnitView.LBS)),
            java.time.LocalDate.parse("2026-01-01"), "p")!!
        assertEquals(100.0, point.value(ProgressionMetric.MaxWeight)!!, 1e-9)
        assertEquals(5u, (point.metrics.getValue(ProgressionMetric.MaxWeight).performance as
            com.yuanjiasu.syntax.domain.SetPerformance.Strength).reps)
    }

    @Test fun breakthroughsStartWithABaselineAndSkipSessionsThatDoNotImprove() {
        val points = ExerciseProgression.points(listOf(
            visit("2026-01-01", load(80.0, 5u)), visit("2026-01-08", load(85.0, 5u)),
            visit("2026-01-15", load(82.5, 5u)), visit("2026-01-22", load(90.0, 5u)),
        ))
        val found = ExerciseProgression.breakthroughs(points, ProgressionMetric.MaxWeight)
        assertEquals(listOf(80.0, 85.0, 90.0), found.map { it.value })
        assertNull(found.first().delta)
        assertEquals(5.0, found.last().delta!!, 1e-9)
    }

    @Test fun paceImprovesWhenItDropsAndBodyweightTracksReps() {
        val runs = ExerciseProgression.points(listOf(visit("2026-02-01", run("5km", "30:00")), visit("2026-02-08", run("5km", "27:30"))))
        val pace = ExerciseProgression.breakthroughs(runs, ProgressionMetric.Pace)
        assertEquals(listOf(360.0, 330.0), pace.map { it.value })
        assertEquals("5:30/km", ProgressionText.value(330.0, ProgressionMetric.Pace, WeightUnit.Kg))
        val reps = ExerciseProgression.points(listOf(visit("2026-02-01", bodyweight(10u), bodyweight(8u))))
        assertEquals(10.0, reps.single().value(ProgressionMetric.MaxReps)!!, 0.0)
        assertEquals(18.0, reps.single().value(ProgressionMetric.TotalReps)!!, 0.0)
    }

    @Test fun textConvertsWeightMetricsToTheDisplayUnit() {
        assertEquals("220.5 lb", ProgressionText.value(100.0, ProgressionMetric.MaxWeight, WeightUnit.Lb))
        assertEquals("+2.5 kg", ProgressionText.delta(2.5, ProgressionMetric.MaxWeight, WeightUnit.Kg))
        assertEquals("Best e1RM · 1 session", ProgressionText.headline(ProgressionMetric.EstimatedOneRepMax, 1))
    }

    @Test fun nearestPointFollowsTheDateAxis() {
        val points = ExerciseProgression.points(listOf(visit("2026-01-01", load(1.0, 1u)),
            visit("2026-01-02", load(2.0, 1u)), visit("2026-01-31", load(3.0, 1u))))
        assertEquals("2026-01-02", ExerciseProgression.nearest(points, 0.2f)!!.date.toString())
        assertEquals("2026-01-31", ExerciseProgression.nearest(points, 0.9f)!!.date.toString())
    }
}
