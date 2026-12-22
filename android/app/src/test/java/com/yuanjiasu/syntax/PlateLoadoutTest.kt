package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.PlateBreakdown
import com.yuanjiasu.syntax.domain.PlateLoadout
import com.yuanjiasu.syntax.domain.WeightUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PlateLoadoutTest {
    private fun empty(unit: WeightUnit = WeightUnit.Kg) = PlateLoadout.start(null, unit)

    @Test fun typedTargetSolvesThePlates() {
        val loadout = empty().editWeight("100")
        assertFalse(loadout.isManual)
        assertEquals(listOf(25.0, 15.0), loadout.breakdown?.perSide)
    }

    @Test fun tappedPlatesSetTheTotalHeaviestFirst() {
        val loadout = empty().selectBar(10.0).addPlate(2.5).addPlate(5.0)
        assertTrue(loadout.isManual)
        assertEquals(listOf(5.0, 2.5), loadout.breakdown?.perSide)
        assertEquals(PlateBreakdown.Fit.Exact, loadout.breakdown?.fit)
        assertEquals("25", loadout.weightText)
    }

    @Test fun addingBuildsOnTheSolvedTarget() {
        val loadout = PlateLoadout.start(100.0, WeightUnit.Kg).addPlate(1.25)
        assertEquals(listOf(25.0, 15.0, 1.25), loadout.breakdown?.perSide)
        assertEquals("102.5", loadout.weightText)
    }

    @Test fun removingAndClearingRecalculates() {
        val removed = PlateLoadout.start(100.0, WeightUnit.Kg).removePlate(0)
        assertEquals(listOf(15.0), removed.breakdown?.perSide)
        assertEquals("50", removed.weightText)
        assertEquals(removed, removed.removePlate(5))
        val cleared = removed.clearPlates()
        assertEquals(emptyList<Double>(), cleared.breakdown?.perSide)
        assertEquals(PlateBreakdown.Fit.BarOnly, cleared.breakdown?.fit)
        assertEquals("20", cleared.weightText)
    }

    @Test fun typingAfterTappingReturnsToTargetMode() {
        val loadout = empty().addPlate(20.0).editWeight("62.5")
        assertFalse(loadout.isManual)
        assertEquals(listOf(20.0, 1.25), loadout.breakdown?.perSide)
    }

    @Test fun switchingBarKeepsTappedPlates() {
        val noBar = empty().addPlate(10.0).selectBar(0.0)
        assertEquals(listOf(10.0), noBar.breakdown?.perSide)
        assertEquals("20", noBar.weightText)
        assertEquals("35", noBar.selectBar(15.0).weightText)
    }

    @Test fun switchingBarResolvesATypedTarget() {
        val womens = PlateLoadout.start(60.0, WeightUnit.Kg).selectBar(15.0)
        assertEquals("60", womens.weightText)
        assertEquals(listOf(20.0, 2.5), womens.breakdown?.perSide)
        assertEquals(listOf(25.0, 5.0), womens.selectBar(0.0).breakdown?.perSide)
    }

    @Test fun switchingUnitResetsBarAndDropsTappedPlates() {
        val pounds = empty().selectBar(10.0).addPlate(20.0).selectUnit(WeightUnit.Lb)
        assertEquals(45.0, pounds.bar, 0.0)
        assertFalse(pounds.isManual)
        assertNull(pounds.breakdown)
        val kilos = pounds.editWeight("225").selectUnit(WeightUnit.Kg)
        assertEquals(20.0, kilos.bar, 0.0)
        assertEquals("225", kilos.weightText)
    }

    @Test fun platesStopAtTheMaximumLoad() {
        val near = PlateLoadout.start(9_990.0, WeightUnit.Kg)
        assertEquals(near.breakdown?.perSide, near.addPlate(25.0).breakdown?.perSide)
    }
}
