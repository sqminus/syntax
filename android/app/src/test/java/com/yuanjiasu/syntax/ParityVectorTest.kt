package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ExerciseDraft
import com.yuanjiasu.syntax.domain.PlateBreakdown
import com.yuanjiasu.syntax.domain.PlateCalculator
import com.yuanjiasu.syntax.domain.RustWorkoutSdk
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.VaultPlanning
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.workingSetNumber
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.time.LocalDate

/** Plate, warmup-number, and planning cases shared with the iOS parity test. */
class ParityVectorTest {
    @Test fun plateVectors() {
        for (row in rows("plates")) {
            val id = row.getString("id")
            val result = solve(row)
            assertEquals(id, doubles(row.getJSONArray("per_side")), result.perSide)
            assertEquals(row.getDouble("loaded"), result.loaded, 1e-9)
            assertEquals(id, row.getString("note"), PlateCalculator.note(result))
            assertFit(id, row, result)
        }
    }

    @Test fun platePresets() {
        val presets = fixture().getJSONObject("plate_presets")
        for ((unit, name) in listOf(WeightUnit.Kg to "kg", WeightUnit.Lb to "lb")) {
            val preset = presets.getJSONObject(name)
            assertEquals(doubles(preset.getJSONArray("bars")), PlateCalculator.bars(unit))
            assertEquals(doubles(preset.getJSONArray("plates")), PlateCalculator.plates(unit))
        }
    }

    @Test fun plateParse() {
        for (row in rows("plate_parse")) {
            val text = row.getString("text")
            if (row.isNull("value")) assertNull(text, PlateCalculator.parse(text))
            else assertEquals(row.getDouble("value"), PlateCalculator.parse(text)!!, 1e-9)
        }
    }

    @Test fun warmupNumbers() {
        for (row in rows("warmup_numbers")) {
            val logged = bools(row.getJSONArray("logged"))
            val draft = bools(row.getJSONArray("draft"))
            val sets = logged.map { warmup ->
                SetRecord(
                    0u, "", warmup, null, null,
                    SetBodyView.Load(40.0, SetUnitView.KG, true, 8u),
                )
            }
            val exercise = ExerciseDraft(
                mode = SetMode.Strength,
                rows = draft.map { SetInput(warmup = it) },
            )
            val numbers = (0 until logged.size + draft.size).map {
                exercise.workingSetNumber(sets, it)
            }
            assertEquals(row.getString("id"), ints(row.getJSONArray("numbers")), numbers)
        }
    }

    @Test fun planningVectors() {
        assumeTrue(
            "Set SYNTAX_SDK_HOST_LIBS to the host SDK directory",
            !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank(),
        )
        for (row in rows("planning")) {
            val planning = VaultPlanning.parse(
                row.getString("schedule"),
                row.getString("goals"),
                RustWorkoutSdk,
            )
            val id = row.getString("id")
            assertDayTitles(id, row.getJSONObject("planned")) { day ->
                planning.days[day]?.planned?.map { it.title }.orEmpty()
            }
            assertDayTitles(id, row.getJSONObject("goals_due")) { day ->
                planning.days[day]?.goals?.map { it.title }.orEmpty()
            }
            for (day in strings(row.getJSONArray("absent"))) {
                val cell = planning.days[LocalDate.parse(day)]
                assertTrue("$id $day", cell?.planned.isNullOrEmpty())
                assertTrue("$id $day", cell?.goals.isNullOrEmpty())
            }
        }
    }
}

private const val FIXTURE = "fixtures/parity/vectors.json"

private fun fixture(): JSONObject {
    var dir = File(System.getProperty("user.dir") ?: ".").absoluteFile
    while (dir != null) {
        val candidate = File(dir, FIXTURE)
        if (candidate.isFile) return JSONObject(candidate.readText())
        dir = dir.parentFile
    }
    error("$FIXTURE not found from ${System.getProperty("user.dir")}")
}

private fun rows(name: String): List<JSONObject> {
    val array = fixture().getJSONArray(name)
    return (0 until array.length()).map { array.getJSONObject(it) }
}

private fun solve(row: JSONObject): PlateBreakdown {
    val target = row.getDouble("target")
    val bar = row.getDouble("bar")
    val unit = weightUnit(row.getString("unit"))
    val available = if (row.has("available")) doubles(row.getJSONArray("available")) else null
    return if (available == null) PlateCalculator.solve(target, bar, unit)
    else PlateCalculator.solve(target, bar, unit, available)
}

private fun assertFit(id: String, row: JSONObject, result: PlateBreakdown) {
    val expected = when (row.getString("fit")) {
        "exact" -> PlateBreakdown.Fit.Exact
        "bar_only" -> PlateBreakdown.Fit.BarOnly
        "remainder" -> PlateBreakdown.Fit.Remainder(row.getDouble("short"))
        else -> error("$id fit")
    }
    assertEquals(id, expected, result.fit)
}

private fun assertDayTitles(id: String, expected: JSONObject, titles: (LocalDate) -> List<String>) {
    for (day in expected.keys().asSequence()) {
        assertEquals("$id $day", strings(expected.getJSONArray(day)), titles(LocalDate.parse(day)))
    }
}

private fun weightUnit(name: String): WeightUnit = when (name) {
    "kg" -> WeightUnit.Kg
    "lb" -> WeightUnit.Lb
    else -> error(name)
}

private fun doubles(array: JSONArray): List<Double> =
    (0 until array.length()).map { array.getDouble(it) }

private fun ints(array: JSONArray): List<Int> = doubles(array).map { it.toInt() }

private fun bools(array: JSONArray): List<Boolean> =
    (0 until array.length()).map { array.getBoolean(it) }

private fun strings(array: JSONArray): List<String> =
    (0 until array.length()).map { array.getString(it) }
