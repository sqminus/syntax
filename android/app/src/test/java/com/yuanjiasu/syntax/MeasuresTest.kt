package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.*
import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.MassUnitSpec
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

class MeasuresTest {
    @Test fun rendersWeightWithStableDecimalFormatting() {
        assertEquals("2.5", quantity(2.5))
        assertEquals("100", quantity(100.0))
        assertEquals("1.24", quantity(1.235))
        assertEquals("—", quantity(Double.NaN))
    }

    @Test fun convertsPreviousPoundsAndFormatsTabularTimerCopy() {
        val set = SetRecord(0u, "", false, null, null, SetBodyView.Load(100.0, SetUnitView.LBS, true, 8u))
        assertEquals("45.36 kg × 8", set.label(WeightUnit.Kg))
        assertEquals("100", SetInput.from(set, WeightUnit.Lb).first)
        assertEquals("00:00", clock(-1))
        assertEquals("01:01", clock(61))
        assertEquals("1:00:01", clock(3601))
    }

    @Test fun steppersClampToZeroAndRespectUnit() {
        assertEquals("0", SetInput(first = "1").stepped(-WeightUnit.Kg.step).first)
        assertEquals("15.5", SetInput(first = "10,5").stepped(WeightUnit.Lb.step).first)
        assertEquals("2.5", SetInput().stepped(WeightUnit.Kg.step).first)
    }

    @Test fun createsWeightAndBodyweightDraftsWithoutInventingMass() {
        val strength = SetInput(first = "2,5", second = "12", warmup = true).spec(SetMode.Strength, WeightUnit.Kg)
        assertEquals(2.5, strength.weight!!, 0.0)
        assertEquals(12u, strength.reps)
        assertEquals(MassUnitSpec.KG, strength.unit)
        assertTrue(strength.warmup)
        val body = SetInput(second = "8").spec(SetMode.Bodyweight, WeightUnit.Lb)
        assertTrue(body.bodyweight)
        assertNull(body.weight)
        assertNull(body.unit)
    }

    @Test fun normalizesDistanceAndDurationForTheSdk() {
        val cardio = SetInput(first = "1,5", second = "8:05").spec(SetMode.Cardio, WeightUnit.Kg)
        assertEquals("1.5km", cardio.distance)
        assertEquals("8:05", cardio.duration)
        assertEquals("90s", SetInput(second = "1m30s").spec(SetMode.Timed, WeightUnit.Kg).duration)
        assertEquals("04:00 /km", pace("1.5km", "6:00"))
        assertEquals("08:00 /mi", pace("2mi", "16:00"))
    }

    @Test fun smartDistanceUnitsNormalizeAndConvertDrafts() {
        for (name in listOf("Sled Push", "Sled Pull", "Farmers Carry", "Sandbag Lunges", "Rowing",
            "SkiErg", "Burpee Broad Jump", "Prowler Push", "Yoke Carry")) {
            assertEquals(DistanceUnit.Metres, DistanceUnit.forExercise(name, WeightUnit.Lb))
        }
        assertEquals(DistanceUnit.Kilometres, DistanceUnit.forExercise("Run", WeightUnit.Kg))
        assertEquals(DistanceUnit.Miles, DistanceUnit.forExercise("Cycling", WeightUnit.Lb))
        val input = SetInput(first = ".4", second = "2.30")
        val run = input.spec(SetMode.Cardio, WeightUnit.Kg, DistanceUnit.Kilometres)
        assertEquals("0.4km", run.distance)
        assertEquals("2:30", run.duration)
        assertEquals("0.02m", SetInput(first = ".02").spec(SetMode.Cardio, WeightUnit.Kg, DistanceUnit.Metres).distance)
        val changed = input.convertDistance(SetMode.Cardio, DistanceUnit.Kilometres, DistanceUnit.Metres)
        assertEquals("400", changed.first)
        assertEquals("20s", SetInput(second = "20").spec(SetMode.Timed, WeightUnit.Kg).duration)
        assertEquals(DistanceUnit.Miles, DistanceUnit.Metres.toggled(WeightUnit.Lb))
        val typed = SetInput(first = "20m").stripDistanceUnit(SetMode.Cardio)
        assertEquals("20", typed.first)
        assertEquals("20km", typed.spec(SetMode.Cardio, WeightUnit.Kg, DistanceUnit.Kilometres).distance)
    }

    @Test fun exerciseDistanceToggleClearsKeypadRowOverrides() {
        val row = SetInput(first = "20", distanceUnit = DistanceUnit.Metres)
        val workout = ActiveWorkout(
            id = "workout", vaultId = "vault", startedAt = null, date = LocalDate.of(2026, 12, 5),
            path = "workouts/run.workout.md",
            document = DocumentView("", EditabilityView.EDITABLE, emptyList(), null, emptyList(), emptyList()),
            exercises = listOf(ExerciseDraft(mode = SetMode.Cardio, distanceUnit = DistanceUnit.Kilometres,
                rows = listOf(row, SetInput(first = "0.5km")))),
        )
        val toggled = workout.toggleDistanceUnit(0).toggleDistanceUnit(0)
        val distance = toggled.distanceUnit(0)
        assertEquals(DistanceUnit.Kilometres, distance)
        val rows = toggled.exercises.single().rows
        assertTrue(rows.all { it.distanceUnit == null && it.distanceUnit(SetMode.Cardio, distance) == distance })
        assertEquals(listOf("20km", "0.5km"), rows.map { it.spec(SetMode.Cardio, WeightUnit.Kg, distance).distance })
    }

    @Test fun leavesTimeAbsentForUnloadedDistances() {
        val input = SetInput(distance = "50")
        val unloaded = input.spec(SetMode.LoadedDistance, WeightUnit.Kg, DistanceUnit.Metres)
        assertEquals("50m", unloaded.distance)
        assertNull(unloaded.duration)
        val loaded = input.copy(first = "152").spec(SetMode.LoadedDistance, WeightUnit.Kg, DistanceUnit.Metres)
        assertEquals("0:00", loaded.duration)
        assertEquals(MassUnitSpec.KG, loaded.unit)
    }

    @Test fun cardioAllowsTimeWithoutDistanceAndLoadRequiresDistance() {
        val split = SetInput(second = "20").spec(SetMode.Cardio, WeightUnit.Kg)
        assertEquals("20s", split.duration)
        assertNull(split.distance)
        assertThrows(IllegalArgumentException::class.java) {
            SetInput(first = "152", second = "20").spec(SetMode.LoadedDistance, WeightUnit.Kg)
        }
    }

    @Test fun rejectsInvalidInputBeforeLogging() {
        assertThrows(IllegalArgumentException::class.java) { SetInput(first = "NaN", second = "5").spec(SetMode.Strength, WeightUnit.Kg) }
        assertThrows(IllegalArgumentException::class.java) { SetInput(first = "10", second = "0").spec(SetMode.Strength, WeightUnit.Kg) }
        assertThrows(IllegalArgumentException::class.java) { SetInput(second = "1:99").spec(SetMode.Timed, WeightUnit.Kg) }
        assertNull(pace("0m", "10:00"))
    }

    @Test fun readsLegacyCustomCatalogWithoutRewritingIt() {
        val source = resource("exercises.json")
        val entry = Exercise.custom(source).single()
        assertEquals("Example Cable Row", entry.name)
        assertEquals(listOf("back"), entry.primary)
        assertEquals("cable", entry.equipment)
        assertTrue(entry.custom)
        assertTrue(entry.matches("cable back"))
    }
}

internal fun resource(name: String): String =
    checkNotNull(
        listOf("compatibility", "workouts", "programs").firstNotNullOfOrNull {
            MeasuresTest::class.java.getResource("/$it/$name")
        }
    ) { "Missing test fixture $name" }.readText()
