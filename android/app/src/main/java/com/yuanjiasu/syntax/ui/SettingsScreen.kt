package com.yuanjiasu.syntax.ui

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
    PageHeader("Settings", back = close)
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
                model.onError("The selected folder did not grant persistent read and write access.")
            }
        }
    }
    val health = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        model.setHealthSync(HealthConnect.permission in granted)
        if (HealthConnect.permission !in granted) model.onError("Health Connect permission was not granted.")
    }

    LazyColumn(contentPadding = PaddingValues(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.lg)) {
        item {
            SyntaxCard {
                SectionLabel("Training")
                SettingRow("Units", settings.unit.label) { choice = "Units" }
                Rule()
                SettingRow("Default rest", RestChoice.label(settings.rest)) { choice = "Default rest" }
            }
        }
        item {
            SyntaxCard {
                SectionLabel("Appearance")
                SettingRow("Theme", settings.theme.name) { choice = "Theme" }
                Rule()
            }
        }
        item {
            SyntaxCard {
                SectionLabel("Vault directory")
                Text(model.vaultLabel, style = MaterialTheme.typography.titleMedium)
                SecondaryButton("Choose folder", { folder.launch(settings.vault) }, Modifier.fillMaxWidth(), !model.busy)
                SecondaryButton("Export Vault", { model.exportVault { shareArchive(context, it, model::onError) } },
                    Modifier.fillMaxWidth(), !model.busy)
                if (settings.vault != null) TextButton(onClick = { choice = "Reset vault" }, enabled = !model.busy) {
                    Text("Use internal vault")
                }
            }
        }
        item { CalendarSettings(model) }
        item { VaultAIRows(model) { editingCoach = true } }
        item {
            val available = healthStatus == HealthConnectClient.SDK_AVAILABLE
            SyntaxCard {
                SectionLabel("Integrations")
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                        Text("Health Connect", style = MaterialTheme.typography.titleMedium)
                        if (!available) Muted("Unavailable on this device")
                    }
                    Switch(checked = settings.health && available, onCheckedChange = { enable ->
                        if (enable) {
                            runCatching { health.launch(setOf(HealthConnect.permission)) }
                                .onFailure { model.onError("Could not open Health Connect permissions.") }
                        } else model.setHealthSync(false)
                    }, enabled = available, modifier = Modifier.semantics {
                        contentDescription = "Sync workouts with Health Connect"
                    })
                }
                if (healthStatus == HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED) {
                    TextButton(onClick = {
                        val intent = Intent(Intent.ACTION_VIEW,
                            Uri.parse("market://details?id=com.google.android.apps.healthdata"))
                        runCatching { context.startActivity(intent) }
                            .onFailure { model.onError("Open Health Connect from the Play Store.") }
                    }) { Text("Install or update Health Connect") }
                }
            }
        }
        item { AboutRows(model) { diagnostic = it } }
    }
    fun dismiss() { choice = "" }
    when (choice) {
        "Units" -> Choices(choice, WeightUnit.entries, settings.unit, ::dismiss, { it.label }) { unit ->
            model.settings { it.copy(unit = unit) }
            dismiss()
        }
        "Default rest" -> Choices(choice, (RestChoice.seconds + settings.rest).distinct().sorted(),
            settings.rest, ::dismiss, RestChoice::label) { seconds ->
            model.settings { it.copy(rest = seconds) }
            dismiss()
        }
        "Theme" -> Choices(choice, ThemeMode.entries, settings.theme, ::dismiss, { it.name }) { theme ->
            model.settings { it.copy(theme = theme) }
            dismiss()
        }
        "Reset vault" -> Confirm("Use internal vault?", "Syntax will open its app storage vault.",
            "Use internal vault", ::dismiss, { dismiss(); model.switchVault(null) })
    }
    diagnostic?.let { result ->
        AlertDialog(onDismissRequest = { diagnostic = null }, title = { Text("Diagnostics") },
            text = { Text(result) }, confirmButton = { TextButton(onClick = { diagnostic = null }) { Text("Done") } })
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
        SectionLabel("About")
        AboutBrandHeader()
        Rule()
        SettingRow("Illustrations", "") { open(ILLUSTRATION_LICENSE) }
        Muted("Workout Guide by Bryl Lim, adapted from Everkinetic (CC BY-SA 4.0).")
        Rule()
        SettingRow("Privacy Policy", "") { open(LegalLinks.privacy) }
        Rule()
        SettingRow("Terms of Use", "") { open(LegalLinks.terms) }
        Rule()
        SettingRow("Support", "") { open(LegalLinks.support) }
        Rule()
        SettingRow("Advanced", if (advanced) "Hide" else "Show") { advanced = !advanced }
        if (advanced) {
            SettingRow("Diagnostics", "Run SDK check") { model.diagnose(showDiagnostics) }
            val skipped = model.vault.snapshot.skipped
            if (skipped.isNotEmpty()) Muted(skipped.joinToString("\n"))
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
            Text("Version ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                style = MaterialTheme.typography.bodySmall, color = colors[Tone.Ink3])
        }
    }
}

@Composable
private fun VaultAIRows(model: SyntaxViewModel, editCoach: () -> Unit) {
    val context = LocalContext.current
    SyntaxCard {
        SectionLabel("Vault & AI")
        SettingRow("Coach profile (coach.md)", "", enabled = model.ready && !model.busy, action = editCoach)
        Rule()
        SettingRow("Copy MCP config", "") {
            val folder = model.settings.vault?.let { model.vaultLabel.substringAfterLast('/') }
            val clipboard = context.getSystemService(ClipboardManager::class.java)
            clipboard.setPrimaryClip(ClipData.newPlainText("Syntax MCP config", mcpConfigSnippet(folder)))
            model.onError("Copied MCP config")
        }
        Muted("Replace the placeholder with your vault path on the computer running Syntax MCP.")
    }
}

private const val ILLUSTRATION_LICENSE = "https://creativecommons.org/licenses/by-sa/4.0/"

private fun shareArchive(context: Context, archive: File, failed: (String) -> Unit) {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", archive)
    val send = Intent(Intent.ACTION_SEND).setType("application/zip").putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    runCatching { context.startActivity(Intent.createChooser(send, "Export Vault")) }
        .onFailure { failed("No app is available to share the vault archive.") }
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
        PageHeader(title) { TextButton(onClick = dismiss) { Text("Done") } }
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
