package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.SyntaxViewModel

internal enum class Tab(val label: Int) { Exercises(R.string.ui_exercises), Train(R.string.ui_train), History(R.string.ui_history) }

@Composable
internal fun SyntaxApp(model: SyntaxViewModel) {
    var tab by rememberSaveable { mutableStateOf(Tab.Train) }
    var historyTab by rememberSaveable { mutableStateOf(HistoryTab.Workouts) }
    var settings by rememberSaveable { mutableStateOf(false) }
    var exercise by rememberSaveable { mutableStateOf<String?>(null) }
    var detail by rememberSaveable { mutableStateOf<String?>(null) }
    val stateHolder = rememberSaveableStateHolder()
    val view = LocalView.current
    val focus = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val snackbar = remember { SnackbarHostState() }
    val workout = model.workout
    val summary = model.summary
    val active = model.activeVisible && workout != null
    val setTimer = model.setTimer
    KeepScreenOn(setTimer?.keepScreenOn == true)

    fun onLogged() {
        focus.clearFocus()
        keyboard?.hide()
        view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM
            else HapticFeedbackConstants.VIRTUAL_KEY)
    }
    fun leave() {
        when {
            summary != null -> model.closeSummary()
            active -> model.closeActive()
            settings -> settings = false
            detail != null -> detail = null
            exercise != null -> exercise = null
            else -> tab = Tab.Train
        }
    }
    BackHandler(summary != null || active || settings || detail != null || exercise != null || tab != Tab.Train) { leave() }
    LaunchedEffect(model.message) {
        val message = model.message ?: return@LaunchedEffect
        snackbar.showSnackbar(message, withDismissAction = true)
        if (model.message == message) model.consumeMessage()
    }

    Scaffold(
        Modifier.fillMaxSize().background(colors[Tone.Surface0]).windowInsetsPadding(WindowInsets.safeDrawing).imePadding(),
        containerColor = colors[Tone.Surface0],
        contentWindowInsets = WindowInsets(0),
        snackbarHost = { SnackbarHost(snackbar) },
        bottomBar = {
            if (!active && summary == null && !settings && detail == null &&
                exercise == null) {
                Column {
                    workout?.let { ActiveMiniBar(it, setTimer, model::resume) }
                    SyntaxTabBar(tab) { tab = it }
                }
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            when {
                summary != null -> WorkoutSummaryScreen(summary, model)
                active -> ActiveWorkoutScreen(model, requireNotNull(workout), ::onLogged)
                settings -> SettingsScreen(model, ::leave)
                detail != null -> {
                    val entry = model.vault.snapshot.history.workouts.firstOrNull { it.path == detail }
                    if (entry != null) WorkoutDetailScreen(entry, model, ::leave)
                    else {
                        PageHeader(stringResource(R.string.ui_workout), back = ::leave)
                        EmptyContent(stringResource(R.string.ui_workout_unavailable), stringResource(R.string.workout_refresh_help))
                    }
                }
                exercise != null -> {
                    ExerciseDetailRoute(model, requireNotNull(exercise), ::leave,
                        rename = { exercise = it }, onWorkout = { detail = it })
                }
                else -> {
                    PageHeader(stringResource(tab.label)) {
                        IconButton(onClick = { settings = true }) { Icon(Icons.Filled.Settings, stringResource(R.string.ui_settings)) }
                    }
                    stateHolder.SaveableStateProvider(tab.name) {
                        when (tab) {
                            Tab.Exercises -> LibraryScreen(model) { exercise = it.name }
                            Tab.Train -> TrainScreen(
                                model, settings = { settings = true }, openWorkout = { detail = it.path },
                                openStats = {
                                    historyTab = HistoryTab.Workouts
                                    tab = Tab.History
                                },
                            )
                            Tab.History -> HistoryScreen(model, historyTab, { historyTab = it },
                                { exercise = it }) { detail = it.path }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SyntaxTabBar(selected: Tab, choose: (Tab) -> Unit) {
    Rule()
    NavigationBar(containerColor = colors[Tone.Surface1], tonalElevation = 0.dp, windowInsets = WindowInsets(0)) {
        Tab.entries.forEach { tab ->
            NavigationBarItem(selected == tab, { choose(tab) }, icon = {
                TabIcon(tab, colors[if (selected == tab) Tone.Ink1 else Tone.Ink2])
            }, label = { Text(stringResource(tab.label)) }, alwaysShowLabel = true,
                colors = NavigationBarItemDefaults.colors(
                    selectedIconColor = colors[Tone.Ink1], selectedTextColor = colors[Tone.Ink1],
                    indicatorColor = colors[Tone.Surface2], unselectedIconColor = colors[Tone.Ink2],
                    unselectedTextColor = colors[Tone.Ink2],
                ))
        }
    }
}

@Composable
private fun TabIcon(tab: Tab, ink: Color) {
    Canvas(Modifier.size(24.dp)) {
        fun point(x: Float, y: Float) = Offset(x * size.width / 24f, y * size.height / 24f)
        val stroke = 2.dp.toPx()
        fun line(a: Offset, b: Offset) = drawLine(ink, a, b, stroke, StrokeCap.Round)
        when (tab) {
            Tab.Exercises -> {
                line(point(3f, 12f), point(21f, 12f))
                line(point(7f, 6f), point(7f, 18f))
                line(point(17f, 6f), point(17f, 18f))
                line(point(4f, 9f), point(4f, 15f))
                line(point(20f, 9f), point(20f, 15f))
            }
            Tab.Train -> {
                val path = Path().apply {
                    moveTo(point(14f, 2f).x, point(14f, 2f).y)
                    lineTo(point(5f, 14f).x, point(5f, 14f).y)
                    lineTo(point(11f, 14f).x, point(11f, 14f).y)
                    lineTo(point(10f, 22f).x, point(10f, 22f).y)
                    lineTo(point(19f, 10f).x, point(19f, 10f).y)
                    lineTo(point(13f, 10f).x, point(13f, 10f).y)
                    close()
                }
                drawPath(path, ink)
            }
            Tab.History -> {
                drawCircle(ink, 9.dp.toPx(), style = Stroke(stroke))
                line(point(12f, 7f), point(12f, 12f))
                line(point(12f, 12f), point(16f, 14f))
            }
        }
    }
}
