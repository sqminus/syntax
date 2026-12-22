package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.VaultDay
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.domain.humanDate
import com.yuanjiasu.syntax.sdk.GoalRecord
import com.yuanjiasu.syntax.vault.PlanEntry
import java.time.LocalDate

@Composable
internal fun GoalMarker(modifier: Modifier = Modifier) {
    Box(modifier.size(7.dp).background(colors[Tone.Yellow], CircleShape))
}

@Composable
internal fun GoalBadge(title: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
        GoalMarker()
        Text("Goal: $title", style = MaterialTheme.typography.labelLarge, color = colors[Tone.Ink1])
    }
}

/** One calendar day: logged workouts, a planned `schedule.md` session, and goal deadlines. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlanDaySheet(
    date: LocalDate, workouts: List<WorkoutEntry>, session: PlanEntry?, goals: List<GoalRecord>,
    enabled: Boolean, dismiss: () -> Unit, open: (WorkoutEntry) -> Unit, start: (PlanEntry) -> Unit,
) {
    ModalBottomSheet(onDismissRequest = dismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = colors[Tone.Surface0]) {
        LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
            item { Text(date.humanDate(), style = MaterialTheme.typography.headlineSmall) }
            if (workouts.isNotEmpty()) item { SectionLabel("Completed") }
            items(workouts, key = { it.path }) { workout ->
                Text(workout.title, Modifier.fillMaxWidth().heightIn(min = 48.dp)
                    .clickable(role = Role.Button) { open(workout) }.padding(vertical = Space.sm),
                    style = MaterialTheme.typography.titleMedium)
            }
            session?.let { item { PlannedSession(it, enabled, start) } }
            items(goals, key = { it.id }) { goal -> SyntaxCard { GoalRow(goal) } }
        }
    }
}

@Composable
private fun PlannedSession(entry: PlanEntry, enabled: Boolean, start: (PlanEntry) -> Unit) {
    SyntaxCard {
        SectionLabel("Planned")
        Text(entry.title, style = MaterialTheme.typography.titleMedium)
        entry.goalTitle?.let { GoalBadge(it) }
        entry.plan.note?.let { Muted(it) }
        Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            entry.plan.exercises.take(6).forEach { (name, target) ->
                Row(horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                    Text(name, Modifier.weight(1f))
                    target?.let { Muted(it, Modifier.weight(1f, fill = false)) }
                }
            }
            if (entry.plan.exercises.size > 6) Muted("+${entry.plan.exercises.size - 6} more")
        }
        PrimaryButton("Start workout", { start(entry) }, Modifier.fillMaxWidth(),
            enabled && entry.plan.exercises.isNotEmpty()) {
            Icon(Icons.Filled.PlayArrow, null, Modifier.size(18.dp))
        }
    }
}

@Composable
internal fun GoalRow(goal: GoalRecord) {
    Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
            GoalMarker()
            Text(goal.title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            goal.targetDate?.let { day ->
                Muted("Due " + (VaultDay.parse(day)?.humanDate() ?: day))
            }
        }
        listOfNotNull(goal.current?.let { "Now $it" }, goal.target?.let { "Target $it" })
            .takeIf { it.isNotEmpty() }?.let { Muted(it.joinToString(" → ")) }
        goal.note?.let { Muted(it) }
    }
}

/** Active goals under the Stats calendar, so goals without a deadline stay visible too. */
@Composable
internal fun GoalsCard(goals: List<GoalRecord>) {
    SyntaxCard {
        SectionLabel("Goals")
        goals.forEachIndexed { index, goal ->
            if (index > 0) Rule()
            GoalRow(goal)
        }
    }
}
