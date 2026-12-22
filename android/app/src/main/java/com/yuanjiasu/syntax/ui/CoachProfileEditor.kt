package com.yuanjiasu.syntax.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.text.font.FontFamily
import com.yuanjiasu.syntax.SyntaxViewModel

private enum class CoachConfirmation { Discard, Reload }

@Composable
internal fun CoachProfileEditor(model: SyntaxViewModel, close: () -> Unit) {
    val vault = rememberSaveable { model.vaultId }
    var initial by rememberSaveable { mutableStateOf<String?>(null) }
    var revision by rememberSaveable { mutableStateOf<String?>(null) }
    var text by rememberSaveable { mutableStateOf("") }
    var confirm by rememberSaveable { mutableStateOf<CoachConfirmation?>(null) }
    val dirty = initial != null && initial != text
    val ready = !model.busy && vault == model.vaultId
    fun load() = model.loadCoach {
        initial = it.text
        revision = it.digest
        text = it.text
    }
    fun leave() {
        if (dirty) confirm = CoachConfirmation.Discard else close()
    }
    LaunchedEffect(Unit) { if (initial == null && vault == model.vaultId) load() }
    BackHandler { if (!model.busy) leave() }
    PageHeader("Coach profile", back = { if (!model.busy) leave() }) {
        TextButton(onClick = { if (dirty) confirm = CoachConfirmation.Reload else load() }, enabled = ready) {
            Text("Reload")
        }
    }
    Column(Modifier.fillMaxWidth()) {
        CoachTextArea(text, { text = it }, initial != null, ready, model.busy)
        PrimaryButton("Save", { model.saveCoach(text, revision, vault, close) },
            Modifier.fillMaxWidth().padding(Space.lg), ready && initial != null && (dirty || revision == null))
    }
    confirm?.let { choice ->
        val reload = choice == CoachConfirmation.Reload
        Confirm(if (reload) "Discard edits and reload?" else "Discard changes?",
            "Your unsaved changes to coach.md will be lost.", if (reload) "Reload" else "Discard",
            { confirm = null }, {
                confirm = null
                if (reload) load() else close()
            }, destructive = true)
    }
}

@Composable
private fun ColumnScope.CoachTextArea(
    text: String, edited: (String) -> Unit, loaded: Boolean, ready: Boolean, busy: Boolean,
) {
    Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = Space.lg)) {
        when {
            !loaded && busy -> Box(Modifier.fillMaxWidth().padding(Space.lg), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
            !loaded -> Muted("Could not open coach.md. Reload to try again.")
            else -> OutlinedTextField(text, edited, Modifier.matchParentSize(),
                enabled = ready, minLines = 8, label = { Text("coach.md") },
                textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace))
        }
    }
}

internal fun mcpConfigSnippet(folderName: String?): String {
    val path = folderName?.let { "/path/to/$it" } ?: "/path/to/your/vault"
    return """
        {
          "mcpServers": {
            "syntax": {
              "command": "syntax",
              "args": ["mcp"],
              "env": { "SYNTAX_VAULT": ${org.json.JSONObject.quote(path).replace("\\/", "/")} }
            }
          }
        }
    """.trimIndent()
}
