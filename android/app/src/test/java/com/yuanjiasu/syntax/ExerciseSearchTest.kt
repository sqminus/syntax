package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.SetMode
import org.junit.Assert.assertEquals
import org.junit.Test

class ExerciseSearchTest {
    private val guillotine = Exercise("Barbell Guillotine Bench Press", SetMode.Strength)
    private val bench = Exercise("Bench Press", SetMode.Strength)
    private val incline = Exercise("Incline Bench Press", SetMode.Strength)
    private val alias = Exercise("Flat Press", SetMode.Strength, aliases = listOf("Bench Press"))
    private val catalog = listOf(guillotine, alias, bench, incline, Exercise("Pull Up", SetMode.Bodyweight))

    @Test fun promotesCanonicalNameAheadOfVariantsAndAliases() {
        assertEquals(listOf(bench, guillotine, alias, incline), Exercise.search(catalog, "  bENch  pREsS "))
    }

    @Test fun keepsCatalogOrderForBlankAndPartialQueries() {
        assertEquals(catalog, Exercise.search(catalog, "   "))
        assertEquals(listOf(guillotine, alias, bench, incline), Exercise.search(catalog, "bench"))
    }

    @Test fun findsOneAndTwoCharacterCjkSubstringsInNamesAndAliases() {
        val sled = Exercise("Sled Push", SetMode.LoadedDistance, aliases = listOf("推雪橇"))
        val squat = Exercise("杠铃深蹲", SetMode.Strength, aliases = listOf("深蹲"))
        val curl = Exercise("Cable Curl", SetMode.Strength, aliases = listOf("绳索二头弯举"))
        val catalog = listOf(sled, squat, curl)
        assertEquals(listOf(sled), Exercise.search(catalog, "橇"))
        assertEquals(listOf(sled), Exercise.search(catalog, "雪橇"))
        assertEquals(listOf(squat), Exercise.search(catalog, "深蹲"))
        assertEquals(listOf(curl), Exercise.search(catalog, "弯举"))
        assertEquals("推雪橇", sled.matchedAlias("雪橇"))
        assertEquals("绳索二头弯举", curl.matchedAlias("弯举"))
        assertEquals(null, squat.matchedAlias("深蹲"))
    }
}
