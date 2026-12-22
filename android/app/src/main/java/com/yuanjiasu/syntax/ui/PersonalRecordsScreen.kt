package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.HistoryIndex
import com.yuanjiasu.syntax.domain.SetPerformance
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.exerciseKey
import com.yuanjiasu.syntax.domain.humanDate

@Composable
internal fun PersonalRecordsScreen(
    history: HistoryIndex, unit: WeightUnit, names: Map<String, String>, progression: (String) -> Unit, open: (String) -> Unit,
) {
    LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
        if (history.records.isEmpty()) item { EmptyContent(stringResource(R.string.records_empty), stringResource(R.string.records_hint)) }
        items(history.records, key = { "${it.exercise.exerciseKey()}/${it.performance.kind}" }) { record ->
            SyntaxCard {
                Row(Modifier.fillMaxWidth().heightIn(min = 44.dp)
                    .clickable(onClickLabel = stringResource(R.string.records_show)) { progression(record.exercise) },
                    verticalAlignment = Alignment.CenterVertically) {
                    Text(names[record.exercise] ?: record.exercise, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, stringResource(R.string.exercise_sessions), tint = colors[Tone.Ink3])
                }
                if (record.performance !is SetPerformance.Strength) Muted(record.performance.title)
                Text(record.performance.display(unit), Modifier.fillMaxWidth().heightIn(min = 44.dp)
                    .clickable { open(record.path) }, style = MaterialTheme.typography.titleMedium)
                record.date?.let { Muted(it.humanDate()) }
                if (record.performance is SetPerformance.Strength) {
                    val estimate = history.strengthEstimates[record.exercise.exerciseKey()]
                    val strength = estimate?.performance as? SetPerformance.Strength
                    if (strength != null) {
                        val text = listOfNotNull(strength.estimate(unit), estimate.date?.humanDate())
                        Muted(text.joinToString(" · "), Modifier.fillMaxWidth().heightIn(min = 44.dp)
                            .clickable { open(estimate.path) })
                    }
                }
            }
        }
    }
}
