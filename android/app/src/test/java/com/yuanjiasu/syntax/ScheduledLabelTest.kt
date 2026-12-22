package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.scheduledLabel
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

/** Matches iOS `UpNextCopy.scheduledLabel`. */
class ScheduledLabelTest {
    private val today = LocalDate.parse("2026-12-03")

    @Test fun relativeDaysNearToday() {
        assertEquals("Today", scheduledLabel("2026-12-03", today))
        assertEquals("Tomorrow", scheduledLabel("2026-12-04", today))
        assertEquals("Yesterday", scheduledLabel("2026-12-02", today))
        assertEquals("3d overdue", scheduledLabel("2026-11-30", today))
        assertEquals("Today", scheduledLabel(" 2026-12-03 ", today))
    }

    @Test fun laterAndYearBoundaryDates() {
        assertEquals("2026-12-10", scheduledLabel("2026-12-10", today))
        assertEquals("Tomorrow", scheduledLabel("2027-01-01", LocalDate.parse("2026-12-31")))
        assertEquals("Yesterday", scheduledLabel("2028-02-29", LocalDate.parse("2028-03-01")))
    }

    @Test fun impossibleOrFreeTextDatesStayAsWritten() {
        val march = LocalDate.parse("2026-03-02")
        for (raw in listOf("2026-02-30", "2026-1-5", "2026-13-01", "soon", "")) {
            assertEquals(raw, scheduledLabel(raw, march))
        }
    }
}
