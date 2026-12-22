package com.yuanjiasu.syntax.domain

import java.time.LocalDate

/** `YYYY-MM-DD` for vault headings, workout file names, and schedule or goal days. */
object VaultDay {
    /** Nil when [value] is not a real ISO day. `2026-02-30` does not roll over. */
    fun parse(value: String): LocalDate? = runCatching { LocalDate.parse(value) }.getOrNull()

    /** Throws when [value] is not a real ISO day, for a stored date that must be present. */
    fun require(value: String): LocalDate = LocalDate.parse(value)

    fun format(date: LocalDate): String = date.toString()
}
