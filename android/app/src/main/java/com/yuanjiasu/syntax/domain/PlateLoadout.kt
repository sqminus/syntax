package com.yuanjiasu.syntax.domain

/**
 * Plate calculator state that works both ways: a typed target solves the plates, and tapped
 * plates set the total. [manualPerSide] is non-null once plates are loaded by hand.
 */
data class PlateLoadout(
    val unit: WeightUnit,
    val bar: Double,
    val weightText: String,
    val manualPerSide: List<Double>? = null,
) {
    val isManual get() = manualPerSide != null

    val breakdown: PlateBreakdown?
        get() {
            manualPerSide?.let { plates ->
                val fit = if (plates.isEmpty()) PlateBreakdown.Fit.BarOnly else PlateBreakdown.Fit.Exact
                return PlateBreakdown(loadedWith(plates), bar, unit, plates, fit)
            }
            return PlateCalculator.parse(weightText)?.let { PlateCalculator.solve(it, bar, unit) }
        }

    fun editWeight(text: String) = copy(weightText = text, manualPerSide = null)

    /** Adds one plate to each side, starting from whatever is on the bar now. */
    fun addPlate(plate: Double): PlateLoadout {
        if (plate <= 0) return this
        val next = (current() + plate).sortedDescending()
        return if (loadedWith(next) > PlateCalculator.MAX_TARGET) this else manual(next)
    }

    /** Takes the plate at [index] (heaviest first) off each side. */
    fun removePlate(index: Int): PlateLoadout {
        val plates = current()
        if (index !in plates.indices) return this
        return manual(plates.filterIndexed { i, _ -> i != index })
    }

    fun clearPlates() = manual(emptyList())

    /** Hand-loaded plates stay on the new bar; a typed target is re-solved for it. */
    fun selectBar(next: Double): PlateLoadout {
        val moved = copy(bar = next)
        return manualPerSide?.let { moved.manual(it) } ?: moved
    }

    /** Plates do not convert between units, so hand-loaded plates come off. */
    fun selectUnit(next: WeightUnit): PlateLoadout {
        if (next == unit) return this
        val reset = copy(unit = next, bar = PlateCalculator.bars(next).first())
        return if (isManual) reset.copy(weightText = "", manualPerSide = null) else reset
    }

    private fun current() = breakdown?.perSide.orEmpty()

    private fun loadedWith(plates: List<Double>) = bar + 2 * plates.sum()

    private fun manual(plates: List<Double>) =
        copy(manualPerSide = plates, weightText = quantity(loadedWith(plates)))

    companion object {
        fun start(initial: Double?, unit: WeightUnit) =
            PlateLoadout(unit, PlateCalculator.bars(unit).first(), initial?.let { quantity(it) }.orEmpty())
    }
}
