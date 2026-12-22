package com.yuanjiasu.syntax.vault

import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.ActiveWorkoutFile
import com.yuanjiasu.syntax.domain.ActiveWorkoutFile.Checkpoint

internal class ActiveWorkoutStore(private val storage: VaultStorage, private val journal: RecoveryJournal) {
    fun checkpoint(previous: ActiveWorkout, updated: ActiveWorkout): ActiveWorkout {
        require(previous.id == updated.id && updated.vaultId == storage.id)
        val firstLog = updated.startedAt != null && previous.isStaged
        val changed = previous.document.formatted != updated.document.formatted
        val pending = when {
            firstLog -> updated.copy(file = Checkpoint(null))
            previous.file is Checkpoint && changed -> updated.copy(file = Checkpoint(flush(previous)))
            else -> updated
        }
        if (!pending.isStaged) journal.save(pending)
        return pending
    }

    // The journal contains the candidate and the digest it may replace, so replay is idempotent.
    fun flush(workout: ActiveWorkout): String? {
        val file = workout.file as? Checkpoint ?: return null
        val bytes = workout.document.formatted.bytes()
        storage.writeRevision(workout.path, bytes, file.expectedDigest)
        return bytes.digest()
    }

    fun discard(workout: ActiveWorkout) {
        require(workout.vaultId == storage.id)
        if (workout.file is Checkpoint) {
            val current = storage.read(workout.path)?.digest()
            val candidate = workout.document.formatted.bytes().digest()
            if (current != null) {
                if (current != candidate && current != workout.file.expectedDigest) throw VaultConflict(workout.path)
                val archived = storage.archive(workout.path, "workouts/.trash-${workout.id}.md", current)
                if (archived == ArchiveResult.CHANGED) throw VaultConflict(workout.path)
            }
        }
        if (workout.file != ActiveWorkoutFile.Staged) journal.clear(workout.vaultId)
    }
}

internal fun VaultStorage.writeRevision(path: String, bytes: ByteArray, expected: String?) {
    val existing = read(path)
    if (existing?.contentEquals(bytes) == true) return
    if (expected != null) {
        replace(path, bytes, expected)
    } else {
        if (existing != null) throw VaultConflict(path)
        try {
            create(path, bytes)
        } catch (conflict: VaultConflict) {
            if (read(path)?.contentEquals(bytes) != true) throw conflict
        }
    }
}
