package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.counted
import com.yuanjiasu.syntax.domain.volumeText
import java.time.YearMonth
import java.time.format.DateTimeFormatter

internal data class HistoryMonth(
    val month: YearMonth?, val workouts: List<WorkoutEntry>, val sets: Int, val volumeKg: Double,
)

internal fun historyMonths(workouts: List<WorkoutEntry>): List<HistoryMonth> =
    workouts.groupBy { entry -> entry.date?.let(YearMonth::from) }.map { (month, entries) ->
        val stats = entries.map { it.stats }
        HistoryMonth(month, entries, stats.sumOf { it.sets }, stats.sumOf { it.volumeKg })
    }

@Composable
internal fun HistoryMonthHeader(group: HistoryMonth, unit: WeightUnit) {
    val title = group.month?.format(DateTimeFormatter.ofPattern("MMMM uuuu")) ?: "Date unavailable"
    val summary = buildList {
        add(counted(group.workouts.size, "workout"))
        add(counted(group.sets, "working set"))
        if (group.volumeKg > 0) add(volumeText(group.volumeKg, unit))
    }.joinToString(" · ")
    Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
        Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
        Muted(summary)
    }
}
