package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.PlateBreakdown
import com.yuanjiasu.syntax.domain.PlateCalculator
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.sdk.ExerciseRecord
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PlateCalculatorTest {
    @Test fun defaultBarsAndPlatesMatchIos() {
        assertEquals(listOf(20.0, 15.0, 10.0, 0.0), PlateCalculator.bars(WeightUnit.Kg))
        assertEquals(listOf(45.0, 35.0, 25.0, 0.0), PlateCalculator.bars(WeightUnit.Lb))
        assertEquals(listOf(45.0, 35.0, 25.0, 10.0, 5.0, 2.5), PlateCalculator.plates(WeightUnit.Lb))
    }

    @Test fun splitsKilogramsHeaviestFirstWithoutDrift() {
        val result = PlateCalculator.solve(142.5, 20.0, WeightUnit.Kg)
        assertEquals(listOf(25.0, 25.0, 10.0, 1.25), result.perSide)
        assertEquals(PlateBreakdown.Fit.Exact, result.fit)
        assertEquals(142.5, result.loaded, 1e-9)
        assertEquals("Exact: 142.5 kg", PlateCalculator.note(result))
    }

    @Test fun reportsTheRemainderWhenPlatesCannotReachTheTarget() {
        val result = PlateCalculator.solve(136.0, 45.0, WeightUnit.Lb)
        assertEquals(listOf(45.0), result.perSide)
        assertEquals(PlateBreakdown.Fit.Remainder(1.0), result.fit)
        assertEquals("Loads 135 lb · 1 lb short", PlateCalculator.note(result))
    }

    @Test fun targetsAtOrUnderTheBarLoadNoPlates() {
        val result = PlateCalculator.solve(20.0, 20.0, WeightUnit.Kg)
        assertEquals(PlateBreakdown.Fit.BarOnly, result.fit)
        assertEquals(emptyList<Double>(), result.perSide)
        assertEquals("Empty bar: 20 kg", PlateCalculator.note(result))
    }

    @Test fun parsesCommaDecimalsAndRejectsNonsense() {
        assertEquals(102.5, PlateCalculator.parse(" 102,5 ")!!, 0.0)
        assertNull(PlateCalculator.parse("-5"))
        assertNull(PlateCalculator.parse("abc"))
        assertNull(PlateCalculator.parse("20000"))
    }

    @Test fun seedsFromTheLastWorkingLoadInItsUnit() {
        fun set(weight: Double?, unit: SetUnitView, warmup: Boolean = false) =
            SetRecord(0u, "", warmup, null, null, SetBodyView.Load(weight, unit, true, 5u))
        val exercise = ExerciseRecord(0u, 2u, "## Squat", "Squat",
            listOf(set(225.0, SetUnitView.LBS), set(60.0, SetUnitView.KG, warmup = true)))
        assertEquals(225.0 to WeightUnit.Lb, PlateCalculator.seed(exercise, WeightUnit.Kg))
        assertEquals(null to WeightUnit.Kg, PlateCalculator.seed(null, WeightUnit.Kg))
    }
}
