package com.yuanjiasu.syntax.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.clock
import com.yuanjiasu.syntax.domain.GymTimeFormatter
import com.yuanjiasu.syntax.integrations.RestTimerService
import kotlinx.coroutines.delay

@Composable
internal fun RestTimerBar(compact: Boolean, hidden: Boolean) {
    val window by RestTimerService.window.collectAsStateWithLifecycle()
    val end = window.end
    var now by remember(end) { mutableLongStateOf(SystemClock.elapsedRealtime()) }
    LaunchedEffect(end) {
        while (now < end) {
            delay(200)
            now = SystemClock.elapsedRealtime()
        }
    }
    val remaining = ((end - now + 999) / 1000).coerceAtLeast(0)
    val progress = ((end - now).toFloat() / (end - window.start).coerceAtLeast(1)).coerceIn(0f, 1f)
    AnimatedVisibility(
        visible = remaining > 0 && !hidden,
        enter = slideInVertically { it / 3 } + fadeIn(),
        exit = slideOutVertically { it / 3 } + fadeOut(),
    ) {
        if (compact) RestTicker(remaining, progress)
        else RestControls(remaining, progress)
    }
}

@Composable
private fun RestControls(remaining: Long, progress: Float) {
    val context = LocalContext.current
    var notificationsEnabled by remember {
        mutableStateOf(Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
    }
    val requestPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        notificationsEnabled = it
    }
    Surface(color = colors[Tone.Surface1], shadowElevation = 4.dp) {
        Column {
            RestProgress(progress)
            Row(Modifier.fillMaxWidth().padding(horizontal = Space.sm).heightIn(min = 56.dp),
                verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = { RestTimerService.adjust(context, -15) }) { Text("−15s") }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(clock(remaining), style = MaterialTheme.typography.titleLarge)
                    Text(stringResource(R.string.timer_rest), style = MaterialTheme.typography.labelSmall, color = colors[Tone.Ink2])
                }
                TextButton(onClick = { RestTimerService.adjust(context, 15) }) { Text("+15s") }
                TextButton(onClick = { RestTimerService.cancel(context) }) { Text(stringResource(R.string.ui_skip)) }
            }
            if (Build.VERSION.SDK_INT >= 33 && !notificationsEnabled) {
                TextButton(onClick = { requestPermission.launch(Manifest.permission.POST_NOTIFICATIONS) },
                    modifier = Modifier.align(Alignment.CenterHorizontally)) { Text(stringResource(R.string.timer_notify)) }
            }
        }
    }
}

@Composable
private fun RestTicker(remaining: Long, progress: Float) {
    val context = LocalContext.current
    Surface(color = colors[Tone.Surface1]) {
        Column {
            RestProgress(progress)
            Row(Modifier.fillMaxWidth().padding(horizontal = Space.md), verticalAlignment = Alignment.CenterVertically) {
                Text("REST ${GymTimeFormatter.clock(remaining)}", Modifier.weight(1f),
                    style = MaterialTheme.typography.labelLarge, maxLines = 1)
                TextButton(onClick = { RestTimerService.adjust(context, -15) }) { Text("−15s") }
                TextButton(onClick = { RestTimerService.adjust(context, 15) }) { Text("+15s") }
                TextButton(onClick = { RestTimerService.cancel(context) }) { Text(stringResource(R.string.ui_skip)) }
            }
        }
    }
}

@Composable
private fun RestProgress(progress: Float) {
    val fraction by animateFloatAsState(progress, tween(200, easing = LinearEasing), label = "Rest progress")
    Box(Modifier.fillMaxWidth().height(2.dp).background(colors[Tone.Line])) {
        Box(Modifier.fillMaxWidth(fraction).height(2.dp).background(colors[Tone.Accent]))
    }
}
