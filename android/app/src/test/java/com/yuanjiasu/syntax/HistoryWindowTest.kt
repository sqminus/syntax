package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.ui.inHistoryWindow
import java.time.LocalDate
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HistoryWindowTest {
    @Test fun usesInclusiveCalendarDays() {
        val today = LocalDate.of(2026, 4, 1)
        assertTrue(inHistoryWindow(today.minusDays(90), today))
        assertFalse(inHistoryWindow(today.minusDays(91), today))
        assertTrue(inHistoryWindow(null, today))
        assertTrue(inHistoryWindow(today.plusDays(1), today))
    }
}
