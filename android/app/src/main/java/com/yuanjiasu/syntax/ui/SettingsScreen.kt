package com.yuanjiasu.syntax.ui

import androidx.compose.ui.res.stringResource
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.RadioButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.yuanjiasu.syntax.BuildConfig
import com.yuanjiasu.syntax.LegalLinks
import com.yuanjiasu.syntax.R
import com.yuanjiasu.syntax.RestChoice
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.ThemeMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.integrations.HealthConnect
import java.io.File

@Composable
internal fun SettingsScreen(model: SyntaxViewModel, close: () -> Unit) {
    var editingCoach by rememberSaveable { mutableStateOf(false) }
    if (editingCoach) {
        CoachProfileEditor(model) { editingCoach = false }
        return
    }
    PageHeader(stringResource(R.string.ui_settings), back = close)
    val context = LocalContext.current
    val settings = model.settings
    var choice by rememberSaveable { mutableStateOf("") }
    var healthStatus by rememberSaveable { mutableStateOf(model.healthStatus) }
    var diagnostic by rememberSaveable { mutableStateOf<String?>(null) }

    LaunchedEffect(model) { model.refreshHealthPermission() }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { healthStatus = model.healthStatus }

    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            try {
                context.contentResolver.takePersistableUriPermission(uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                model.switchVault(uri)
            } catch (_: SecurityException) {
                model.onError(context.getString(R.string.vault_permission))
            }
        }
    }
    val health = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        model.setHealthSync(HealthConnect.permission in granted)
        if (HealthConnect.permission !in granted) model.onError(context.getString(R.string.health_permission))
    }

    LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.lg)) {
        item {
            SyntaxCard {
                SectionLabel(stringResource(R.string.ui_training))
                SettingRow(stringResource(R.string.ui_units), settings.unit.label) { choice = "Units" }
                Rule()
                SettingRow(stringResource(R.string.ui_rest), RestChoice.label(settings.rest)) { choice = "Default rest" }
            }
        }
        item {
            SyntaxCard {
                SectionLabel(stringResource(R.string.ui_appearance))
                SettingRow(stringResource(R.string.ui_theme), stringResource(settings.theme.titleRes)) { choice = "Theme" }
                if (android.os.Build.VERSION.SDK_INT >= 33) {
                    Rule()
                    SettingRow(stringResource(R.string.ui_language), "") {
                        val intent = Intent(android.provider.Settings.ACTION_APP_LOCALE_SETTINGS,
                            Uri.fromParts("package", context.packageName, null))
                        runCatching { context.startActivity(intent) }.onFailure {
                            runCatching { context.startActivity(Intent(android.provider.Settings.ACTION_LOCALE_SETTINGS)) }
                                .onFailure { model.onError(context.getString(R.string.settings_language_unavailable)) }
                        }
                    }
                }
            }
        }
        item {
            SyntaxCard {
                SectionLabel(stringResource(R.string.ui_vault))
                Text(model.vaultLabel, style = MaterialTheme.typography.titleMedium)
                SecondaryButton(stringResource(R.string.ui_choose_folder), { folder.launch(settings.vault) }, Modifier.fillMaxWidth(), !model.busy)
                SecondaryButton(stringResource(R.string.ui_export_vault), { model.exportVault { shareArchive(context, it, model::onError) } },
                    Modifier.fillMaxWidth(), !model.busy)
                if (settings.vault != null) TextButton(onClick = { choice = "Reset vault" }, enabled = !model.busy) {
                    Text(stringResource(R.string.ui_use_internal_vault))
                }
            }
        }
        item { CalendarSettings(model) }
        item { VaultAIRows(model) { editingCoach = true } }
        item {
            val available = healthStatus == HealthConnectClient.SDK_AVAILABLE
            SyntaxCard {
                SectionLabel(stringResource(R.string.ui_integrations))
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                        Text(stringResource(R.string.health_name), style = MaterialTheme.typography.titleMedium)
                        if (!available) Muted(stringResource(R.string.health_unavailable))
                    }
                    val syncLabel = stringResource(R.string.health_sync)
                    Switch(checked = settings.health && available, onCheckedChange = { enable ->
                        if (enable) {
                            runCatching { health.launch(setOf(HealthConnect.permission)) }
                                .onFailure { model.onError(context.getString(R.string.health_open)) }
                        } else model.setHealthSync(false)
                    }, enabled = available, modifier = Modifier.semantics {
                        contentDescription = syncLabel
                    })
                }
                if (healthStatus == HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED) {
                    TextButton(onClick = {
                        val intent = Intent(Intent.ACTION_VIEW,
                            Uri.parse("market://details?id=com.google.android.apps.healthdata"))
                        runCatching { context.startActivity(intent) }
                            .onFailure { model.onError(context.getString(R.string.health_store)) }
                    }) { Text(stringResource(R.string.health_install)) }
                }
            }
        }
        item { AboutRows(model) { diagnostic = it } }
    }
    val themeLabels = ThemeMode.entries.associateWith { stringResource(it.titleRes) }
    fun dismiss() { choice = "" }
    when (choice) {
        "Units" -> Choices(stringResource(R.string.ui_units), WeightUnit.entries, settings.unit, ::dismiss, { it.label }) { unit ->
            model.settings { it.copy(unit = unit) }
            dismiss()
        }
        "Default rest" -> Choices(stringResource(R.string.ui_rest), (RestChoice.seconds + settings.rest).distinct().sorted(),
            settings.rest, ::dismiss, RestChoice::label) { seconds ->
            model.settings { it.copy(rest = seconds) }
            dismiss()
        }
        "Theme" -> Choices(stringResource(R.string.ui_theme), ThemeMode.entries, settings.theme, ::dismiss, { themeLabels.getValue(it) }) { theme ->
            model.settings { it.copy(theme = theme) }
            dismiss()
        }
        "Reset vault" -> Confirm(stringResource(R.string.settings_internal), stringResource(R.string.settings_internal_hint),
            stringResource(R.string.ui_use_internal_vault), ::dismiss, { dismiss(); model.switchVault(null) })
    }
    diagnostic?.let { result ->
        AlertDialog(onDismissRequest = { diagnostic = null }, title = { Text(stringResource(R.string.ui_diagnostics)) },
            text = { Text(result) }, confirmButton = { TextButton(onClick = { diagnostic = null }) { Text(stringResource(R.string.ui_done)) } })
    }
}

@Composable
private fun AboutRows(model: SyntaxViewModel, showDiagnostics: (String) -> Unit) {
    val context = LocalContext.current
    var advanced by rememberSaveable { mutableStateOf(false) }
    fun open(url: String) {
        if (!LegalLinks.open(context, url)) model.onError(context.getString(R.string.browser_unavailable))
    }
    SyntaxCard {
        SectionLabel(stringResource(R.string.ui_about))
        AboutBrandHeader()
        Rule()
        SettingRow(stringResource(R.string.ui_illustrations), "") { open(ILLUSTRATION_LICENSE) }
        Muted(stringResource(R.string.settings_credit))
        Rule()
        SettingRow(stringResource(R.string.ui_privacy_policy), "") { open(LegalLinks.privacy) }
        Rule()
        SettingRow(stringResource(R.string.ui_terms_of_use), "") { open(LegalLinks.terms) }
        Rule()
        SettingRow(stringResource(R.string.ui_support), "") { open(LegalLinks.support) }
        Rule()
        SettingRow(stringResource(R.string.ui_advanced), if (advanced) stringResource(R.string.ui_hide) else stringResource(R.string.ui_show)) { advanced = !advanced }
        if (advanced) {
            SettingRow(stringResource(R.string.ui_diagnostics), stringResource(R.string.settings_sdk)) { model.diagnose(showDiagnostics) }
            val skipped = model.vault.snapshot.skipped
            if (skipped.isNotEmpty()) Muted(stringResource(R.string.settings_skipped, skipped.size))
        }
    }
}

@Composable
private fun AboutBrandHeader() {
    val markShape = RoundedCornerShape(Space.md)
    Row(horizontalArrangement = Arrangement.spacedBy(Space.md), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(56.dp).background(Color(0xFF141414), markShape)
                .border(1.dp, colors[Tone.Line], markShape),
            contentAlignment = Alignment.Center,
        ) {
            Image(painterResource(R.drawable.ic_syntax), contentDescription = null, modifier = Modifier.size(48.dp))
        }
        Column {
            Text("Syntax", style = MaterialTheme.typography.titleMedium)
            Text(stringResource(R.string.settings_version, BuildConfig.VERSION_NAME, BuildConfig.VERSION_CODE),
                style = MaterialTheme.typography.bodySmall, color = colors[Tone.Ink3])
        }
    }
}

@Composable
private fun VaultAIRows(model: SyntaxViewModel, editCoach: () -> Unit) {
    val context = LocalContext.current
    SyntaxCard {
        SectionLabel(stringResource(R.string.ui_vault_ai))
        SettingRow(stringResource(R.string.settings_coach), "", enabled = model.ready && !model.busy, action = editCoach)
        Rule()
        SettingRow(stringResource(R.string.settings_mcp_copy), "") {
            val folder = model.settings.vault?.let { model.vaultLabel.substringAfterLast('/') }
            val clipboard = context.getSystemService(ClipboardManager::class.java)
            clipboard.setPrimaryClip(ClipData.newPlainText("Syntax MCP config", mcpConfigSnippet(folder)))
            model.onError(context.getString(R.string.settings_mcp_copied))
        }
        Muted(stringResource(R.string.settings_mcp_hint))
    }
}

private const val ILLUSTRATION_LICENSE = "https://creativecommons.org/licenses/by-sa/4.0/"

private fun shareArchive(context: Context, archive: File, failed: (String) -> Unit) {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", archive)
    val send = Intent(Intent.ACTION_SEND).setType("application/zip").putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    runCatching { context.startActivity(Intent.createChooser(send, context.getString(R.string.ui_export_vault))) }
        .onFailure { failed(context.getString(R.string.settings_share_error)) }
}

@Composable
private fun SettingRow(title: String, value: String, enabled: Boolean = true, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 42.dp).clickable(enabled = enabled, onClick = action),
        horizontalArrangement = Arrangement.spacedBy(Space.sm), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        Muted(value)
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = colors[Tone.Ink3])
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun <T> Choices(
    title: String, choices: List<T>, selected: T, dismiss: () -> Unit, label: (T) -> String,
    preview: @Composable (T) -> Unit = {}, choose: (T) -> Unit,
) {
    ModalBottomSheet(onDismissRequest = dismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors[Tone.Surface0]) {
        PageHeader(title) { TextButton(onClick = dismiss) { Text(stringResource(R.string.ui_done)) } }
        LazyColumn(Modifier.selectableGroup(), contentPadding = PaddingValues(horizontal = Space.lg, vertical = Space.sm)) {
            items(choices) { choice ->
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
                    .selectable(selected = choice == selected, role = Role.RadioButton) { choose(choice) },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.md)) {
                    RadioButton(selected = choice == selected, onClick = null)
                    Text(label(choice), Modifier.weight(1f))
                    preview(choice)
                }
            }
        }
    }
}

private val ThemeMode.titleRes: Int
    get() = when (this) {
        ThemeMode.System -> R.string.ui_theme_system
        ThemeMode.Light -> R.string.ui_theme_light
        ThemeMode.Dark -> R.string.ui_theme_dark
    }
