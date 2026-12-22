package com.yuanjiasu.syntax.ui

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import com.yuanjiasu.syntax.R
import com.yuanjiasu.syntax.SyntaxViewModel

@Composable
internal fun CalendarSettings(model: SyntaxViewModel) {
    val state = model.calendarState
    val context = LocalContext.current
    var denied by rememberSaveable { mutableStateOf(false) }
    var choosing by rememberSaveable { mutableStateOf(false) }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        denied = it.size != 2 || !it.values.all { result -> result }
        choosing = !denied
        model.publishCalendar()
    }
    Column {
        Text(stringResource(R.string.calendar_title), style = MaterialTheme.typography.titleMedium)
        state.choices[state.selected]?.let { Text(stringResource(R.string.calendar_selected, it)) }
        TextButton(onClick = {
            if (state.choices.isEmpty()) {
                request.launch(arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR))
            } else choosing = !choosing
        }) { Text(stringResource(R.string.calendar_choose)) }
        if (choosing) {
            if (state.choices.isEmpty()) Text(stringResource(R.string.calendar_empty))
            TextButton(onClick = { choosing = false; model.publishCalendar(-1) }) {
                Text(stringResource(R.string.calendar_off))
            }
            state.choices.forEach { (id, name) ->
                TextButton(onClick = { choosing = false; model.publishCalendar(id) }) { Text(name) }
            }
        }
        if (state.denied || denied && state.choices.isEmpty()) {
            TextButton(onClick = {
                context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:${context.packageName}")))
            }) { Text(stringResource(R.string.calendar_permission)) }
        }
        if (state.failed || state.denied) {
            Text(stringResource(R.string.calendar_error))
            TextButton(onClick = { model.publishCalendar() }) { Text(stringResource(R.string.calendar_retry)) }
        }
    }
}
