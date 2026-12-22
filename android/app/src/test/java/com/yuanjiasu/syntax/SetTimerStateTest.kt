package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetTimerState
import com.yuanjiasu.syntax.domain.TimedSet
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SetTimerStateTest {
    private val set = TimedSet("workout", "exercise", "row", "Plank", targetSeconds = 5)

    @Test fun countdownUsesDeadlineWhenReturningFromBackgroundAndLogging() {
        val timer = SetTimerState.start(set, 1_000)
        assertEquals("3", timer.display(1_000))
        assertEquals("1", timer.display(3_999))
        assertTrue(timer.keepScreenOn)
        assertNull(timer.stopAndLog(3_999))
        val result = requireNotNull(timer.stopAndLog(76_000))
        assertEquals(set, result.set)
        assertEquals(72L, result.seconds)
        val input = result.applyTo(SetInput(second = "0:05", warmup = true))
        assertEquals("1:12", input.second)
        assertTrue(input.secondEntered)
        assertTrue(input.warmup)
    }

    @Test fun skippingPausingAndResumingPreserveElapsedTime() {
        val running = SetTimerState.start(set, 1_000).skip(1_500)
        assertEquals("0:02", running.display(3_800))
        val paused = running.togglePause(3_800)
        assertFalse(paused.keepScreenOn)
        assertEquals(2L, paused.stopAndLog(20_000)?.seconds)
        val resumed = paused.togglePause(20_000)
        assertTrue(resumed.keepScreenOn)
        assertEquals("0:04", resumed.display(22_600))
        assertEquals("+0:00", resumed.display(22_700))
        assertEquals("+0:04", resumed.display(26_700))
        assertEquals(9L, resumed.stopAndLog(26_700)?.seconds)
    }

    @Test fun skipAfterDeadlineKeepsElapsedTimeAndCanRunWithoutATarget() {
        val timer = SetTimerState.start(set.copy(targetSeconds = null), 1_000).skip(54_000)
        assertEquals("0:50", timer.display(54_000))
        assertEquals(50L, timer.stopAndLog(54_000)?.seconds)
    }
}
