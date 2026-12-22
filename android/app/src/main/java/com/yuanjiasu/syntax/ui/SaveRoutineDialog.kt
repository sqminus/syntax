package com.yuanjiasu.syntax.ui

import com.yuanjiasu.syntax.R
import androidx.compose.ui.res.stringResource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.yuanjiasu.syntax.SyntaxViewModel
import com.yuanjiasu.syntax.domain.WorkoutEntry
import com.yuanjiasu.syntax.vault.PlanEntry
import com.yuanjiasu.syntax.vault.RoutineDraft
import com.yuanjiasu.syntax.vault.RoutineSave

@Composable
internal fun SaveRoutineDialog(
    entry: WorkoutEntry, model: SyntaxViewModel, dismiss: () -> Unit, saved: () -> Unit = {},
) {
    SaveRoutineDialog(entry.path, entry.title, model, dismiss, saved) { name, conflict, done ->
        model.saveRoutine(name, entry, conflict, done)
    }
}

@Composable
internal fun SaveRoutineDialog(entry: PlanEntry, model: SyntaxViewModel, dismiss: () -> Unit) {
    SaveRoutineDialog(entry.path, entry.title, model, dismiss, {}) { name, conflict, done ->
        model.saveRoutine(name, entry, conflict, done)
    }
}

@Composable
private fun SaveRoutineDialog(
    path: String, title: String, model: SyntaxViewModel, dismiss: () -> Unit, saved: () -> Unit,
    save: (String, (RoutineSave.Conflict) -> Unit, () -> Unit) -> Unit,
) {
    var conflict by rememberSaveable(path, stateSaver = ConflictSaver) {
        mutableStateOf<RoutineSave.Conflict?>(null)
    }
    val complete: () -> Unit = { dismiss(); saved() }
    val replacement = conflict
    if (replacement == null) {
        TextEntryDialog(stringResource(R.string.ui_save_routine), stringResource(R.string.ui_routine_name), title, dismiss, saving = model.busy) {
            save(it, { existing -> conflict = existing }, complete)
        }
    } else {
        Confirm("Replace routine?", "A routine named “${replacement.draft.title}” already exists.", "Replace",
            dismiss, {
                if (!model.busy) model.overwriteRoutine(replacement, complete)
            }, destructive = true, busy = model.busy)
    }
}

/** Keeps a pending overwrite across rotation; the digest still guards against a changed file. */
private val ConflictSaver = Saver<RoutineSave.Conflict?, ArrayList<String>>(
    save = { conflict ->
        conflict?.let { arrayListOf(it.draft.title, it.draft.path, it.draft.markdown, it.digest, it.vaultId) }
    },
    restore = { values ->
        RoutineSave.Conflict(RoutineDraft(values[0], values[1], values[2]), values[3], values[4])
    },
)
