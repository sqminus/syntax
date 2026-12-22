package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.CatalogLanguage
import com.yuanjiasu.syntax.domain.Exercise
import org.junit.Assert.*
import org.junit.Test
import java.io.File

internal object CatalogFixture {
    private val folder = generateSequence(File("").absoluteFile) { it.parentFile }
        .map { it.resolve("ios/Syntax/Catalog") }.first { it.isDirectory }

    fun read(file: String) = folder.resolve(file).readBytes()
    val catalog = read("exercise-catalog.json")
    val exercises = Exercise.catalog(catalog.decodeToString())
    val chinese = CatalogLanguage.load("zh-Hans", catalog, ::read)
}

class CatalogLanguageTest {
    private val exercises = CatalogFixture.exercises
    private val chinese = CatalogFixture.chinese
    private val bench = exercises.single { it.catalogId == "bench-press" }

    @Test fun searchReturnsOriginalObjectsAndDoesNotExtendStoredAliases() {
        val index = chinese.index(exercises)
        for (query in listOf("卧推", "平板卧推", "ＢＥＮＣＨ　Press", "胸部 杠铃 bench press", "杠铃 bench", "BP", "ｂｐ")) {
            val matches = index.search(query)
            assertTrue(bench in matches)
            assertSame(bench, matches.first())
        }
        assertTrue(index.containsNameOrAlias("平板卧推"))
        assertFalse("平板卧推" in bench.aliases)
        assertFalse("bp" in bench.aliases)
        assertTrue(index.containsNameOrAlias("bp"))
        assertSame(bench, Exercise.search(exercises, "bp").first())
        assertEquals("卧推", chinese.name(bench))
        assertEquals("Bench Press", CatalogLanguage.English.name(bench))
        assertEquals("杠铃", chinese.equipment(bench))
        assertEquals("胸部", chinese.group(bench.group))
        assertTrue(bench in index.search("胸肌"))
        assertEquals(setOf("barbell-row", "dumbbell-row"),
            index.search("俯身划船").take(2).map { it.catalogId }.toSet())
    }

    @Test fun customExercisesNeverReceiveBuiltinIdsOrLabels() {
        val custom = Exercise.custom("""[{"id":"bench-press","name":"周一卧推"},{"name":"卧推"}]""")
        assertTrue(custom.all { it.catalogId == null })
        assertEquals(listOf("周一卧推", "卧推"), custom.map(chinese::name))
        assertEquals(setOf(bench, custom[1]), chinese.index(listOf(bench) + custom)
            .search("卧推").take(2).toSet())
    }

    @Test fun translatedStepsAreCompleteOrUseEnglish() {
        val curl = exercises.single { it.catalogId == "dumbbell-curl" }
        assertTrue(chinese.instructions(curl).first().startsWith("直立"))
        assertEquals(curl.instructions.size, chinese.instructions(curl).size)
        val changed = curl.copy(instructions = listOf("Updated step"))
        assertEquals(changed.instructions, chinese.instructions(changed))
        val missing = exercises.first { it.instructions.isNotEmpty() && chinese.name(it) == it.name }
        assertEquals(missing.instructions, chinese.instructions(missing))
    }

    @Test fun missingCorruptOrIncompatibleAssetsFallBackToEnglish() {
        val bytes = CatalogFixture.catalog
        val english = CatalogLanguage.English
        assertSame(english, CatalogLanguage.load("en", bytes) { fail("no pack for English"); byteArrayOf() })
        assertSame(english, CatalogLanguage.load("zh-Hant", bytes, CatalogFixture::read))
        assertSame(english, CatalogLanguage.load("zh-Hans", bytes + 0, CatalogFixture::read))
        assertSame(english, CatalogLanguage.load("zh-Hans", bytes) { file ->
            if ("manifest" in file) CatalogFixture.read(file) else byteArrayOf()
        })
        assertSame(english, CatalogLanguage.load("zh-Hans", bytes) { file ->
            CatalogFixture.read(file).decodeToString().replace("\"schema\":1", "\"schema\":99").encodeToByteArray()
        })
    }
}
