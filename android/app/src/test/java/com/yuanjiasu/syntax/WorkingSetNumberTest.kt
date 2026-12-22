package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.ExerciseDraft
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.workingSetNumber
import com.yuanjiasu.syntax.sdk.SetBodyView
import com.yuanjiasu.syntax.sdk.SetRecord
import com.yuanjiasu.syntax.sdk.SetUnitView
import org.junit.Assert.assertEquals
import org.junit.Test

/** Working-set numbering must skip warmup rows the same way whether a row is logged or still a draft. */
class WorkingSetNumberTest {
    private fun logged(warmup: Boolean) =
        SetRecord(0u, "", warmup, null, null, SetBodyView.Load(40.0, SetUnitView.KG, true, 8u))
    private fun row(warmup: Boolean) = SetInput(warmup = warmup)

    @Test fun freshExerciseNumbersDraftRowsOneThroughFour() {
        val draft = ExerciseDraft(mode = SetMode.Strength, rows = List(4) { row(warmup = false) })
        assertEquals(listOf(1, 2, 3, 4), (0..3).map { draft.workingSetNumber(emptyList(), it) })
    }

    @Test fun leadingUnloggedWarmupDoesNotShiftSubsequentDraftNumbers() {
        val draft = ExerciseDraft(mode = SetMode.Strength,
            rows = listOf(row(warmup = true), row(warmup = false), row(warmup = false)))
        assertEquals(1, draft.workingSetNumber(emptyList(), 0))
        assertEquals(1, draft.workingSetNumber(emptyList(), 1))
        assertEquals(2, draft.workingSetNumber(emptyList(), 2))
    }

    @Test fun numberingContinuesAcrossLoggedAndDraftRowsSkippingBothWarmupKinds() {
        val sets = listOf(logged(warmup = true), logged(warmup = false))
        val draft = ExerciseDraft(mode = SetMode.Strength,
            rows = listOf(row(warmup = true), row(warmup = false), row(warmup = false)))

        // Logged rows: warmup -> 1 (shown as "W"), working -> 1.
        assertEquals(1, draft.workingSetNumber(sets, 0))
        assertEquals(1, draft.workingSetNumber(sets, 1))
        // Draft rows pick up after the one logged working set: warmup draft -> 2 ("W"),
        // then working draft rows -> 2, 3.
        assertEquals(2, draft.workingSetNumber(sets, 2))
        assertEquals(2, draft.workingSetNumber(sets, 3))
        assertEquals(3, draft.workingSetNumber(sets, 4))
    }
}
