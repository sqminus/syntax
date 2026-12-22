package com.yuanjiasu.syntax.vault

import com.yuanjiasu.syntax.domain.WorkoutSdk
import com.yuanjiasu.syntax.sdk.PlanExercise
import java.util.Locale

internal data class RoutineDraft(val title: String, val path: String, val markdown: String)

internal sealed interface RoutineSave {
    data object Saved : RoutineSave
    data class Conflict(val draft: RoutineDraft, val digest: String, val vaultId: String) : RoutineSave
}

internal class RoutineStore(private val storage: VaultStorage, private val sdk: WorkoutSdk) {
    fun save(title: String, names: List<String>): RoutineSave =
        savePlan(title, names.map { PlanExercise(it, null) })

    fun savePlan(title: String, exercises: List<PlanExercise>): RoutineSave {
        val name = title.trim().replace(Regex("\\s+"), " ")
        val slug = routineSlug(name)
        require(slug.isNotEmpty()) { "Enter a routine name with letters or numbers." }
        // WORKAROUND: The pinned SDK uses ASCII slugs. Use its renderer and supply the Unicode heading here.
        val rendered = sdk.routine("Routine", exercises.map { it.name }).markdown
        val body = if (exercises.all { it.target == null }) rendered.substringAfter('\n') else planBody(exercises)
        val draft = RoutineDraft(name, "programs/$slug.md", "# $name\n$body")
        try {
            storage.writeRevision(draft.path, draft.markdown.bytes(), expected = null)
        } catch (conflict: VaultConflict) {
            val existing = storage.read(draft.path) ?: throw conflict
            val current = existing.utf8()
            if (current == draft.preservingTargets(current)) return RoutineSave.Saved
            return RoutineSave.Conflict(draft, existing.digest(), storage.id)
        }
        return RoutineSave.Saved
    }

    private fun planBody(exercises: List<PlanExercise>): String {
        val body = exercises.joinToString(separator = "\n", prefix = "\n## Exercises\n", postfix = "\n") {
            "- ${it.name}" + (it.target?.let { target -> " | $target" } ?: "")
        }
        require(sdk.plan("# Routine\n$body").exercises == exercises) { "Could not save these exercise targets." }
        return body
    }

    fun overwrite(conflict: RoutineSave.Conflict) {
        val (draft, digest, vaultId) = conflict
        if (vaultId != storage.id) throw VaultConflict(draft.path)
        val current = storage.read(draft.path) ?: throw VaultConflict(draft.path)
        if (current.digest() != digest) throw VaultConflict(draft.path)
        storage.replace(draft.path, draft.preservingTargets(current.utf8()).bytes(), digest)
    }
}

internal fun routineSlug(name: String): String = Regex("""[^\p{L}\p{N}]+""")
    .replace(name.lowercase(Locale.ROOT), "-").trim('-')

private fun RoutineDraft.preservingTargets(existing: String): String {
    val targets = existing.lineSequence().dropWhile { it.trim() != "## Targets" }.iterator()
    if (!targets.hasNext()) return markdown
    val section = buildList {
        add(targets.next())
        while (targets.hasNext()) {
            val raw = targets.next()
            val line = raw.trimStart()
            if (line.startsWith("## ") || line.startsWith("# ")) break
            add(raw)
        }
    }.joinToString("\n").trimEnd('\n')
    return "$markdown\n$section\n"
}
