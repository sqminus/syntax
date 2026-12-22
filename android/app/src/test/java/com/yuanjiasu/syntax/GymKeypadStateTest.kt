package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.DistanceUnit
import com.yuanjiasu.syntax.domain.GymCommit
import com.yuanjiasu.syntax.domain.GymField
import com.yuanjiasu.syntax.domain.GymKeypadState
import com.yuanjiasu.syntax.domain.GymTimeFormatter
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.ui.editValue
import org.junit.Assert.assertEquals
import org.junit.Test

class GymKeypadStateTest {
    @Test fun timeEntryAndBackspaceUseColonFreeDigits() {
        val time = GymKeypadState(GymField.Time, replaceOnDigit = false)
        val hold = "230".fold("") { text, digit -> time.digits(text, digit.toString()) }
        assertEquals("2:30", hold)
        assertEquals(hold, SetInput(second = hold).spec(SetMode.Timed, WeightUnit.Kg).duration)
        assertEquals("0:45", GymTimeFormatter.formatDigits("45"))
        assertEquals("1:02:03", GymTimeFormatter.formatDigits("0010203"))
        assertEquals("0:23", time.backspace(hold))
        assertEquals("0:02", time.backspace("0:23"))
        assertEquals("", time.backspace("0:02"))
        assertEquals("11:22:33", time.digits("11:22:33", "00"))
        assertEquals("0:45", time.digits("0:45", "."))
    }

    @Test fun firstDigitReplacesAndNumericFieldsEnforceTheirOwnCaps() {
        val weight = GymKeypadState(GymField.Weight)
        assertEquals("8", weight.digits("75.5", "8"))
        assertEquals("0.", weight.digits("75.5", "."))
        val continued = weight.copy(replaceOnDigit = false)
        assertEquals("12345.67", continued.digits("12345.67", "8"))
        assertEquals("1234567", continued.digits("1234567", "."))
        assertEquals("1234567", continued.digits("1234567", "00"))
        assertEquals("12.5", continued.digits("12.5", "."))
        val distance = GymKeypadState(GymField.Distance, false)
        assertEquals("1500", distance.digits("15m", "00"))
        assertEquals("1", distance.backspace("15m"))
        val reps = GymKeypadState(GymField.Reps, false)
        assertEquals("1230", reps.digits("123", "00"))
        assertEquals("9999", reps.digits("9999", "9"))
        assertEquals("12", reps.digits("12", "."))
    }

    @Test fun loggedDistanceEditsFeedTheKeypadWithoutAnExistingSuffix() {
        val keys = GymKeypadState(GymField.Distance, replaceOnDigit = false)
        val unit = DistanceUnit.Kilometres
        val existing = SetInput(first = "1.5km")
        val numeric = keys.field.display(existing, SetMode.Cardio, unit)
        val edited = keys.field.write(existing, SetMode.Cardio, keys.digits(numeric, ".") + unit.label)
        assertEquals("1.5km", edited.spec(SetMode.Cardio, WeightUnit.Kg, unit).distance)
    }

    @Test fun steppersTrackFieldAndUnit() {
        val metres = DistanceUnit.Metres
        val kg = WeightUnit.Kg
        val weight = GymKeypadState(GymField.Weight)
        assertEquals("82.5", weight.step("80", 1, kg, metres))
        assertEquals("85", weight.step("80", 1, WeightUnit.Lb, metres))
        val distance = GymKeypadState(GymField.Distance)
        assertEquals("15", distance.step("10m", 1, kg, metres))
        assertEquals("1.5", distance.step("2km", -1, kg, DistanceUnit.Kilometres))
        val time = GymKeypadState(GymField.Time)
        assertEquals("0:45", time.step("30s", 1, kg, metres))
        assertEquals("0:00", time.step("0:10", -1, kg, metres))
        val reps = GymKeypadState(GymField.Reps)
        assertEquals("9999", reps.step("9999", 1, kg, metres))
    }

    @Test fun rejectedDistanceKeysKeepOnlyOneUnitInEditedValue() {
        val field = GymField.Distance
        val keys = GymKeypadState(field, replaceOnDigit = false)
        val unit = DistanceUnit.Kilometres

        for (mode in listOf(SetMode.Cardio, SetMode.LoadedDistance)) {
            for ((stored, key) in listOf("5.5km" to ".", "5.km" to ".", "1234567km" to ".", "1234567km" to "9")) {
                val input = field.write(SetInput(), mode, stored)
                val next = keys.digits(field.editValue(input, mode, unit), key)
                val updated = field.write(input, mode, next + unit.label)
                assertEquals(stored, updated.distanceText(mode))
            }
        }
    }

    @Test fun commitAdvancesToMissingRequiredFieldOrValidatesSet() {
        val weight = GymKeypadState(GymField.Weight)
        val kg = WeightUnit.Kg
        val metres = DistanceUnit.Metres
        val input = SetInput(first = "80")
        assertEquals(GymCommit.Next, weight.commit(input, SetMode.Strength, kg, metres))
        assertEquals(GymCommit.Log, weight.commit(input.copy(second = "10"), SetMode.Strength, kg, metres))
        assertEquals(GymCommit.Disabled, weight.commit(input.copy(second = "0"), SetMode.Strength, kg, metres))
        assertEquals(GymCommit.Next, weight.commit(input, SetMode.LoadedDistance, kg, metres))
        assertEquals(GymCommit.Log, weight.commit(input.copy(distance = "20"), SetMode.LoadedDistance, kg, metres))
        val time = GymKeypadState(GymField.Time)
        assertEquals(GymCommit.Disabled, time.commit(SetInput(second = "1:61"), SetMode.Timed, kg, metres))
        assertEquals(WeightUnit.Lb.sdk, input.copy(second = "10", massUnit = WeightUnit.Lb).spec(SetMode.Strength, kg).unit)
    }
}
