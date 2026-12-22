package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.HistoryIndex
import com.yuanjiasu.syntax.domain.VaultDay
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.humanDate
import java.time.LocalDate

@Composable
internal fun rememberOpenWorkoutDay(history: HistoryIndex, open: (WorkoutEntry) -> Unit): (LocalDate) -> Unit {
    var agenda by rememberSaveable { mutableStateOf<String?>(null) }
    agenda?.let { day ->
        val date = VaultDay.require(day)
        val entries = history.workoutsByDay[date].orEmpty()
        // The day's workouts can vanish on refresh or archive; drop the agenda rather than show it empty.
        if (entries.isEmpty()) LaunchedEffect(day) { agenda = null }
        else CalendarAgenda(date, entries, { agenda = null }) {
            agenda = null
            open(it)
        }
    }
    return { date ->
        val entries = history.workoutsByDay[date].orEmpty()
        when (entries.size) {
            0 -> Unit
            1 -> open(entries.single())
            else -> agenda = VaultDay.format(date)
        }
    }
}

@Composable
private fun CalendarAgenda(
    date: LocalDate, workouts: List<WorkoutEntry>, dismiss: () -> Unit, open: (WorkoutEntry) -> Unit,
) {
    AlertDialog(onDismissRequest = dismiss, title = { Text(date.humanDate()) },
        text = {
            LazyColumn {
                items(workouts, key = { it.path }) { workout ->
                    Text(workout.title, Modifier.fillMaxWidth().heightIn(min = 48.dp)
                        .clickable(role = Role.Button) { open(workout) }.padding(vertical = Space.sm))
                }
            }
        },
        confirmButton = { TextButton(onClick = dismiss) { Text("Close") } })
}
