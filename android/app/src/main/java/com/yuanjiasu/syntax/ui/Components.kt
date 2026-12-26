package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
internal fun PageHeader(
    title: String,
    modifier: Modifier = Modifier,
    back: (() -> Unit)? = null,
    trailing: @Composable RowScope.() -> Unit = {},
) {
    Row(modifier.fillMaxWidth().padding(start = if (back == null) Space.lg else Space.xs, end = Space.sm)
        .heightIn(min = 58.dp), verticalAlignment = Alignment.CenterVertically) {
        if (back != null) IconButton(onClick = back) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
        }
        Text(title, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis,
            style = if (back == null) MaterialTheme.typography.headlineLarge else MaterialTheme.typography.titleLarge)
        trailing()
    }
}

@Composable
internal fun SectionLabel(text: String, modifier: Modifier = Modifier) {
    Text(text.uppercase(), modifier, style = MaterialTheme.typography.labelMedium.copy(letterSpacing = 0.6.sp),
        color = colors[Tone.Ink2])
}

@Composable
internal fun Muted(text: String, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) {
    Text(text, modifier, color = colors[Tone.Ink2], style = MaterialTheme.typography.bodyMedium,
        maxLines = maxLines, overflow = TextOverflow.Ellipsis)
}

@Composable
internal fun SyntaxCard(
    modifier: Modifier = Modifier,
    padding: androidx.compose.ui.unit.Dp = Space.lg,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(modifier.fillMaxWidth(), shape = cardShape, color = colors[Tone.Surface1],
        border = BorderStroke(1.dp, colors[Tone.Line])) {
        Column(Modifier.padding(padding), verticalArrangement = Arrangement.spacedBy(Space.md), content = content)
    }
}

@Composable
internal fun PrimaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    leading: @Composable (() -> Unit)? = null,
) {
    Button(onClick, modifier.heightIn(min = 44.dp), enabled, shape = controlShape) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
            leading?.invoke()
            Text(text)
        }
    }
}

@Composable
internal fun SecondaryButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    OutlinedButton(onClick, modifier.heightIn(min = 44.dp), enabled, shape = controlShape,
        border = BorderStroke(1.dp, colors[Tone.Line]),
        colors = ButtonDefaults.outlinedButtonColors(containerColor = colors[Tone.Surface1])) {
        Text(text)
    }
}

@Composable
internal fun SearchBox(query: String, update: (String) -> Unit, hint: String, modifier: Modifier = Modifier) {
    val focus = LocalFocusManager.current
    OutlinedTextField(query, update, modifier.fillMaxWidth(), singleLine = true,
        label = { Text(hint) }, leadingIcon = { Icon(Icons.Filled.Search, null, Modifier.size(20.dp)) },
        trailingIcon = if (query.isNotEmpty()) {
            { IconButton(onClick = { update("") }) { Icon(Icons.Filled.Close, "Clear search") } }
        } else null,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
        shape = controlShape)
}

@Composable
internal fun Rule() = HorizontalDivider(color = colors[Tone.Line])

@Composable
internal fun Confirm(
    title: String,
    message: String?,
    confirm: String,
    dismiss: () -> Unit,
    action: () -> Unit,
    destructive: Boolean = false,
    busy: Boolean = false,
) {
    AlertDialog(onDismissRequest = { if (!busy) dismiss() }, title = { Text(title) }, text = if (message == null) null else { { Text(message) } },
        confirmButton = { TextButton(onClick = action, enabled = !busy) {
            Text(confirm, color = if (busy) colors[Tone.Ink3] else if (destructive) colors[Tone.Red] else colors[Tone.Accent])
        } }, dismissButton = { TextButton(onClick = dismiss, enabled = !busy) { Text(stringResource(R.string.ui_cancel)) } })
}

@Composable
internal fun StatStrip(stats: List<Pair<String, String>>, modifier: Modifier = Modifier, valueLines: Int = 1) {
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
        stats.forEach { (label, value) ->
            Column(Modifier.weight(1f).background(colors[Tone.Surface2], controlShape).padding(Space.sm),
                horizontalAlignment = Alignment.CenterHorizontally) {
                Text(value, style = MaterialTheme.typography.titleMedium, maxLines = valueLines)
                Text(label, style = MaterialTheme.typography.labelSmall, color = colors[Tone.Ink2],
                    maxLines = 1)
            }
        }
    }
}

@Composable
internal fun EmptyContent(title: String, text: String? = null, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(vertical = Space.xl), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            if (text != null) Muted(text)
        }
    }
}
