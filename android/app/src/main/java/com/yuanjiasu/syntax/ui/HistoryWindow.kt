package com.yuanjiasu.syntax.ui

import java.time.LocalDate
import java.time.temporal.ChronoUnit

internal fun inHistoryWindow(day: LocalDate?, today: LocalDate): Boolean =
    day == null || ChronoUnit.DAYS.between(day, today) <= 90L
