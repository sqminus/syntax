package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.humanDate
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.TextStyle
import java.time.temporal.TemporalAdjusters.previousOrSame
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun TrainScreen(
    model: SyntaxViewModel, settings: () -> Unit, openWorkout: (WorkoutEntry) -> Unit, openStats: () -> Unit,
) {
    val snapshot = model.vault.snapshot
    val ready = model.ready && !model.busy
    val last = snapshot.history.workouts.firstOrNull()
    val openDay = rememberOpenWorkoutDay(snapshot.history, openWorkout)
    PullToRefreshBox(isRefreshing = model.refreshing, onRefresh = model::refresh) {
        LazyColumn(contentPadding = PaddingValues(start = Space.lg, end = Space.lg, top = Space.sm, bottom = Space.xl),
            verticalArrangement = Arrangement.spacedBy(Space.lg)) {
            model.vault.error?.let { message ->
                item {
                    SyntaxCard {
                        Text(stringResource(R.string.ui_vault_unavailable), style = MaterialTheme.typography.titleMedium)
                        Muted(message)
                        TextButton(onClick = settings) { Text(stringResource(R.string.ui_vault_settings)) }
                    }
                }
            }
            snapshot.upNext?.let { next ->
                item(key = next.path) { UpNextPlanCard(next, model, ready) }
            }
            item {
                PrimaryButton(stringResource(R.string.ui_start_empty), model::startEmpty, Modifier.fillMaxWidth(), ready) {
                    Icon(Icons.Filled.Add, null, Modifier.size(19.dp))
                }
            }
            last?.let {
                item {
                    SyntaxCard {
                        Muted(listOfNotNull(last.title, last.date?.humanDate()).joinToString(" · "))
                        ThumbStrip(last.document.exercises.map { it.name }, model::exercise)
                        SecondaryButton(stringResource(R.string.ui_repeat_last), { model.repeat(last) }, Modifier.fillMaxWidth(), ready)
                    }
                }
            }
            item {
                val today = LocalDate.now()
                val week = today.with(previousOrSame(DayOfWeek.MONDAY))
                WeeklyRhythm(today, week, snapshot.history.workoutsByDay.keys, openDay, openStats)
            }
            item { SectionLabel(stringResource(R.string.ui_routines)) }
            if (snapshot.routines.isEmpty()) {
                item { Muted(stringResource(R.string.ui_empty_routines)) }
            }
            items(snapshot.routines, key = { it.path }) { plan ->
                RoutineCard(plan, model, ready)
            }
        }
    }
}

@Composable
private fun WeeklyRhythm(
    today: LocalDate, monday: LocalDate, trainingDays: Set<LocalDate>,
    openDay: (LocalDate) -> Unit, openStats: () -> Unit,
) {
    SyntaxCard {
        val count = (0L..6L).count { monday.plusDays(it) in trainingDays }
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
            .clickable(role = Role.Button, onClickLabel = stringResource(R.string.ui_open_history), onClick = openStats),
            verticalAlignment = Alignment.CenterVertically) {
            SectionLabel(stringResource(R.string.ui_this_week), Modifier.weight(1f))
            Muted(if (count == 1) stringResource(R.string.ui_one_day) else stringResource(R.string.ui_training_days, count))
            Muted(" ›")
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
            for (i in 0L..6L) {
                val day = monday.plusDays(i)
                val trained = day in trainingDays
                val current = today == day
                val dayName = day.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.getDefault())
                Column(Modifier.weight(1f)
                    .then(if (trained) Modifier.clickable(role = Role.Button) { openDay(day) } else Modifier)
                    .semantics {
                        contentDescription = "$dayName ${day.dayOfMonth}" + if (trained) ", workout logged" else ""
                    }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                    Text(dayName, style = MaterialTheme.typography.labelSmall, color = colors[Tone.Ink2])
                    Text(day.dayOfMonth.toString(), style = MaterialTheme.typography.labelMedium,
                        color = colors[if (current) Tone.OnAccent else Tone.Ink1],
                        modifier = Modifier.background(colors[if (current) Tone.Accent else Tone.Surface2], CircleShape)
                            .padding(horizontal = Space.sm, vertical = Space.xs))
                    Text(if (trained) "●" else "·", style = MaterialTheme.typography.labelSmall,
                        color = colors[if (trained) Tone.Green else Tone.Ink3])
                }
            }
        }
    }
}
