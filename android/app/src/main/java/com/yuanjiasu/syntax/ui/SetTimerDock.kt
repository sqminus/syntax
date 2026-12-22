package com.yuanjiasu.syntax.ui

import android.view.View
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.GymTimeFormatter
import com.yuanjiasu.syntax.domain.SetTimerState
import kotlinx.coroutines.delay

@Composable
internal fun SetTimerDock(state: SetTimerState, model: SyntaxViewModel, onLogged: () -> Unit) {
    val now = setTimerNow(state)
    val phase = state.at(now)
    LaunchedEffect(state, phase) {
        if (state is SetTimerState.GetReady && phase is SetTimerState.Running) model.advanceSetTimer()
    }
    val ready = phase is SetTimerState.GetReady
    val elapsed = phase.elapsedSeconds(now)
    val target = state.set.targetSeconds
    val reached = target != null && elapsed >= target
    val status = when (phase) {
        is SetTimerState.GetReady -> stringResource(R.string.timer_ready)
        is SetTimerState.Paused -> stringResource(R.string.timer_paused)
        is SetTimerState.Running -> target?.let { stringResource(R.string.timer_target, GymTimeFormatter.clock(it)) } ?: stringResource(R.string.timer_hold)
    }
    Surface(color = colors[Tone.Surface1]) {
        Column {
            Rule()
            Column(Modifier.fillMaxWidth().padding(Space.md), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(model.historyLabel(state.set.exerciseName), style = MaterialTheme.typography.titleMedium, maxLines = 1,
                            overflow = TextOverflow.Ellipsis)
                        Muted(status)
                    }
                    Text(phase.display(now), color = colors[if (reached) Tone.Green else Tone.Ink1],
                        style = MaterialTheme.typography.headlineMedium.copy(fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Bold))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
                    GymKey(stringResource(R.string.ui_cancel), enabled = !model.busy, compact = true, action = model::cancelSetTimer)
                    if (ready) {
                        GymKey(stringResource(R.string.ui_skip), Modifier.weight(1f), enabled = !model.busy, action = model::skipSetCountdown)
                    } else {
                        GymKey(if (phase is SetTimerState.Paused) stringResource(R.string.ui_resume) else stringResource(R.string.exercise_pause),
                            enabled = !model.busy, compact = true, action = model::toggleSetPause)
                        GymKey(stringResource(R.string.timer_log), Modifier.weight(1f).heightIn(min = 56.dp), green = true,
                            enabled = elapsed > 0 && !model.busy) { model.logSetTimer(onLogged) }
                    }
                }
            }
        }
    }
}

@Composable
internal fun setTimerNow(state: SetTimerState): Long {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var now by remember(state) { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(state, lifecycle) {
        if (state is SetTimerState.Paused) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                now = System.currentTimeMillis()
                delay(200)
            }
        }
    }
    return now
}

@Composable
internal fun KeepScreenOn(enabled: Boolean) {
    val view: View = LocalView.current
    DisposableEffect(view, enabled) {
        val previous = view.keepScreenOn
        if (enabled) view.keepScreenOn = true
        onDispose { if (enabled) view.keepScreenOn = previous }
    }
}
