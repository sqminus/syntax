package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.PersonalRecord
import com.yuanjiasu.syntax.domain.SetPerformance
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.WorkoutReceipt
import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.HeadingView
import com.yuanjiasu.syntax.sdk.MetadataRecord
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.junit.Assert.assertEquals
import org.junit.Test

class WorkoutReceiptTest {
    @Test fun formatsWorkingVolumeDurationAndRecordsInTheSelectedUnit() {
        val lift = SetRecord(0u, "", false, null, null, SetBodyView.Load(100.0, SetUnitView.KG, true, 5u))
        val run = SetRecord(0u, "", false, null, null, SetBodyView.Cardio("2km", "10:00", null))
        val entry = workout(listOf(exercise(0, "Squat", listOf(lift.copy(warmup = true), lift)),
            exercise(1, "Run", listOf(run))))
        val record = PersonalRecord("Squat", SetPerformance.Strength(100.0, 5u), entry.date, entry.path)

        val receipt = WorkoutReceipt.from(entry, listOf(record), WeightUnit.Lb)

        assertEquals("Hybrid", receipt.title)
        assertEquals(listOf("Duration" to "01:01", "Sets" to "2", "Volume" to "1102.31 lb", "Distance" to "1.24 mi"),
            receipt.stats)
        assertEquals("2 km", WorkoutReceipt.from(entry, listOf(record), WeightUnit.Kg).stats.toMap()["Distance"])
        assertEquals(listOf("Squat" to "1 set", "Run" to "1 set"), receipt.exercises)
        assertEquals(listOf("Squat" to "220.46 lb × 5"), receipt.records)
    }

    @Test fun longReceiptsCapSectionsAndKeepTotals() {
        val entry = workout((0..8).map { exercise(it, "Exercise $it", emptyList()) })
        val records = entry.document.exercises.map {
            PersonalRecord(it.name, SetPerformance.Bodyweight(12u), entry.date, entry.path)
        }
        val receipt = WorkoutReceipt.from(entry, records, WeightUnit.Kg)
        assertEquals(6, receipt.exercises.size)
        assertEquals(6, receipt.records.size)
        assertEquals(3, receipt.moreExercises)
        assertEquals(3, receipt.moreRecords)
    }

    private fun exercise(index: Int, name: String, sets: List<SetRecord>) =
        ExerciseRecord(index.toUInt(), 2u, name, name, sets)

    private fun workout(exercises: List<ExerciseRecord>): WorkoutEntry = WorkoutEntry(
        "workouts/hybrid.workout.md",
        DocumentView("", EditabilityView.EDITABLE, emptyList(), HeadingView("2026-12-05", "Hybrid"),
            listOf(MetadataRecord("duration", "61s")), exercises),
        "",
    )
}
