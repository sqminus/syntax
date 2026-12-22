package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ActiveExerciseLayout
import org.junit.Assert.*
import org.junit.Test

class ActiveExerciseLayoutTest {
    @Test fun supersetAdvancesAfterWorkingSetsAndRestsOnlyOncePerRound() {
        val group = ActiveExerciseLayout(collapsed = setOf("row")).configureGroup(
            emptyList(), listOf("bench", "row"), advance = true,
        )
        val warmup = group.recordSet("bench", warmup = true, pending = setOf("bench", "row"))
        assertEquals(group, warmup.layout)
        val bench = warmup.layout.recordSet("bench", warmup = false, pending = setOf("bench", "row"))
        assertFalse(bench.rest)
        assertNull(bench.layout.next)
        assertEquals("row", bench.layout.focused)
        assertFalse("row" in bench.layout.collapsed)

        val row = bench.layout.recordSet("row", warmup = false, pending = setOf("bench"))
        assertTrue(row.rest)
        assertNull(row.layout.next)
        assertEquals("bench", row.layout.focused)
        assertEquals(setOf<String>(), row.layout.supersets.single().roundDone)
        val lastBench = row.layout.recordSet("bench", warmup = false, pending = emptySet())
        assertTrue(lastBench.rest)
        assertNull(lastBench.layout.next)
    }

    @Test fun repeatedTapOnOneMemberDoesNotCompleteTheOtherMembersTurn() {
        val group = ActiveExerciseLayout().configureGroup(emptyList(), listOf("bench", "row"), advance = false)
        val first = group.recordSet("bench", warmup = false, pending = setOf("bench", "row"))
        val twice = first.layout.recordSet("bench", warmup = false, pending = setOf("row"))
        assertFalse(twice.rest)
        assertEquals("row", twice.layout.next)
        assertNull(twice.layout.focused)
        assertNull(twice.layout.focus("row").next)
        assertEquals("row", twice.layout.focus("bench").next)
        assertTrue(twice.layout.recordSet("row", warmup = false, pending = emptySet()).rest)
    }
}
