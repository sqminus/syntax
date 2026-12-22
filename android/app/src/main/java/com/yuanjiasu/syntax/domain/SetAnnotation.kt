package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.SetRecord

/** RPE and a short note for one set, as the set sheet edits them. */
data class SetAnnotation(val rpe: Double? = null, val note: String? = null) {
    val label: String?
        get() = listOfNotNull(rpe?.let { "RPE ${quantity(it)}" }, note).joinToString(" · ").ifEmpty { null }

    companion object {
        /** 6 to 10 in half steps, matching iOS. */
        val rpeChoices: List<Double> = (12..20).map { it / 2.0 }

        fun of(set: SetRecord) = SetAnnotation(set.rpe, set.note)
        fun of(input: SetInput) = SetAnnotation(input.rpe, input.note)

        /** One line, no quotes: the set line stores the note between double quotes. */
        fun cleanNote(text: String): String? =
            text.replace('"', '\'').lines().joinToString(" ") { it.trim() }.trim().ifEmpty { null }
    }
}
