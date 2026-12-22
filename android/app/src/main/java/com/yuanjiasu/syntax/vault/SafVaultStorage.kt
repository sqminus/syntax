package com.yuanjiasu.syntax.vault

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.system.Os
import android.system.OsConstants
import androidx.documentfile.provider.DocumentFile
import java.io.IOException
import java.util.UUID

class SafVaultStorage(context: Context, private val tree: Uri) : VaultStorage {
    private val resolver = context.contentResolver
    private val root = requireNotNull(DocumentFile.fromTreeUri(context, tree)).uri
    override val id = tree.toString()
    override val label: String
        get() = DocumentsContract.getTreeDocumentId(tree).substringAfter(':').ifBlank { "Selected folder" }

    @Synchronized
    override fun list(directory: String): List<String> {
        val folder = folder(segments(directory), create = false) ?: return emptyList()
        return children(folder).filterNot { it.directory }.map { "$directory/${it.name}" }.sorted()
    }

    @Synchronized
    override fun snapshotEntries(directory: String): List<VaultFile> {
        val folder = folder(segments(directory), create = false) ?: return emptyList()
        return safSnapshotEntries(directory, {
            val entries = children(folder)
            if (directory == "workouts" || directory == "programs") recoverEdits(folder, entries) else entries
        }, ::readUri)
    }

    @Synchronized
    override fun read(path: String): ByteArray? {
        val parts = segments(path)
        val parent = folder(parts.dropLast(1), create = false) ?: return null
        val name = parts.last()
        var entry = find(parent, name)
        if (entry == null && isEditableFile(parts)) {
            restoreEdit(parent, "$editBackupPrefix$name", name)
            entry = find(parent, name)
        }
        if (entry?.directory == true) throw IOException("$path is a folder")
        return entry?.let { readUri(it.uri) }
    }

    @Synchronized
    override fun create(path: String, bytes: ByteArray) {
        val parts = segments(path)
        val parent = checkNotNull(folder(parts.dropLast(1), create = true))
        val name = parts.last()
        if (find(parent, name) != null) throw VaultConflict(path)

        withStagedDocument(parent, path, bytes) { staging ->
            publish(parent, staging, name, path, bytes)
        }
    }

    @Synchronized
    override fun replace(path: String, bytes: ByteArray, expected: String) {
        val parts = segments(path)
        require(isEditableFile(parts))
        val parent = folder(parts.dropLast(1), create = false) ?: throw VaultConflict(path)
        val name = parts.last()
        val backupName = "$editBackupPrefix$name"
        val backupPath = (parts.dropLast(1) + backupName).joinToString("/")
        if (find(parent, name) == null && read(backupPath)?.digest() == expected) {
            restoreEdit(parent, backupName, name)
        }
        val current = find(parent, name) ?: throw VaultConflict(path)
        if (readUri(current.uri).digest() != expected) throw VaultConflict(path)
        withStagedDocument(parent, path, bytes) { staging ->
            retireEditBackup(parent, name)
            if (archive(path, backupPath, expected) != ArchiveResult.ARCHIVED) throw VaultConflict(path)
            try {
                publish(parent, staging, name, path, bytes, retainUnverifiedCopy = true)
            } catch (failure: Exception) {
                runCatching { restoreEdit(parent, backupName, name) }
                throw failure
            }
            runCatching { find(parent, backupName)?.let { DocumentsContract.deleteDocument(resolver, it.uri) } }
        }
    }

    private fun withStagedDocument(parent: Uri, path: String, bytes: ByteArray, write: (Uri) -> Unit) {
        val stagingName = ".syntax-${UUID.randomUUID()}.tmp"
        val staging = createDocument(parent, "application/octet-stream", stagingName)
        var published = false
        try {
            resolver.openOutputStream(staging, "wt")?.use { it.write(bytes) }
                ?: throw IOException("Could not write $path")
            if (!readUri(staging).contentEquals(bytes)) throw IOException("Could not verify $path")
            write(staging)
            published = true
        } finally {
            if (!published) runCatching {
                if (find(parent, stagingName)?.uri == staging) DocumentsContract.deleteDocument(resolver, staging)
            }
        }
    }

    private fun publish(parent: Uri, staging: Uri, name: String, path: String, bytes: ByteArray,
        retainUnverifiedCopy: Boolean = false) {
        if (find(parent, name) != null) throw VaultConflict(path)
        val stagedIdentity = if (retainUnverifiedCopy) localFileIdentity(staging) else null
        val renamed = rename(staging, name)
        try {
            if (find(parent, name)?.uri != renamed) {
                if (!retainUnverifiedCopy) DocumentsContract.deleteDocument(resolver, renamed)
                throw IOException("The folder provider changed the name of $path")
            }
            if (!readUri(renamed).contentEquals(bytes)) throw IOException("Could not verify $path")
        } catch (failure: Exception) {
            if (retainUnverifiedCopy) runCatching {
                // Path-based document IDs can be reused by an independent writer.
                val ours = if (stagedIdentity == null) renamed == staging
                    else stagedIdentity == localFileIdentity(renamed)
                if (ours && find(parent, name)?.uri == renamed) {
                    rename(renamed, ".trash-unverified-edit-${UUID.randomUUID()}.md")
                }
            }
            throw failure
        }
    }

    private fun localFileIdentity(uri: Uri): Pair<Long, Long>? = runCatching {
        resolver.openFileDescriptor(uri, "r")?.use { descriptor ->
            val stat = Os.fstat(descriptor.fileDescriptor)
            if (OsConstants.S_ISREG(stat.st_mode)) stat.st_dev to stat.st_ino else null
        }
    }.getOrNull()

    // SAF has no atomic replace. Restore the original if the app stopped after backing it up.
    private fun recoverEdits(parent: Uri, entries: List<SafDocument<Uri>>): List<SafDocument<Uri>> {
        val names = entries.mapTo(hashSetOf()) { it.name }
        val interrupted = entries.filter {
            !it.directory && it.name.startsWith(editBackupPrefix) && it.name.endsWith(".md")
        }.filter { backup ->
            val name = backup.name.removePrefix(editBackupPrefix)
            !name.startsWith('.') && name !in names
        }
        if (interrupted.isEmpty()) return entries
        interrupted.forEach { backup ->
            val name = backup.name.removePrefix(editBackupPrefix)
            runCatching { restoreEdit(parent, backup.name, name) }
        }
        return children(parent)
    }

    private fun restoreEdit(parent: Uri, backupName: String, name: String) {
        if (find(parent, name) == null) {
            find(parent, backupName)?.takeUnless { it.directory }?.let { rename(it.uri, name) }
        }
    }

    @Synchronized
    override fun archive(path: String, archive: String, expected: String): ArchiveResult {
        val source = segments(path)
        val target = segments(archive)
        require(source.dropLast(1) == target.dropLast(1))
        val parent = folder(source.dropLast(1), create = false) ?: return ArchiveResult.MISSING
        val current = find(parent, source.last())
        val previous = find(parent, target.last())
        if (previous != null && readUri(previous.uri).digest() != expected) throw VaultConflict(archive)
        if (current == null) return if (previous != null) ArchiveResult.ARCHIVED else ArchiveResult.MISSING
        if (readUri(current.uri).digest() != expected) return ArchiveResult.CHANGED
        if (previous != null) return ArchiveResult.CHANGED
        if (source.size == 2 && source.first() in editableFolders && target.last().startsWith(".trash-")) {
            retireEditBackup(parent, source.last())
        }
        val moved = rename(current.uri, target.last())
        if (find(parent, target.last())?.uri != moved || readUri(moved).digest() != expected) {
            if (find(parent, source.last()) == null) rename(moved, source.last())
            throw IOException("The folder provider changed $path during archiving")
        }
        return ArchiveResult.ARCHIVED
    }

    private fun retireEditBackup(parent: Uri, name: String) {
        val backup = find(parent, "$editBackupPrefix$name") ?: return
        // Preserve an earlier backup without treating it as the current replacement.
        val retiredName = ".trash-edit-${UUID.randomUUID()}.md"
        val retired = rename(backup.uri, retiredName)
        if (find(parent, retiredName)?.uri != retired) {
            throw IOException("Could not archive a previous edit of $name")
        }
    }

    private fun folder(parts: List<String>, create: Boolean): Uri? {
        var parent = root
        for (part in parts) {
            val entry = find(parent, part)
            parent = when {
                entry?.directory == true -> entry.uri
                entry != null -> throw IOException("$part is a file")
                create -> createDocument(parent, Document.MIME_TYPE_DIR, part).also { created ->
                    if (find(parent, part)?.uri != created) throw IOException("Could not create $part")
                }
                else -> return null
            }
        }
        return parent
    }

    private fun find(parent: Uri, name: String): SafDocument<Uri>? {
        val matches = children(parent).filter { it.name == name }
        if (matches.size > 1) throw VaultConflict(name)
        return matches.singleOrNull()
    }

    private fun children(parent: Uri): List<SafDocument<Uri>> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(parent))
        val fields = arrayOf(
            Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE,
        )
        return resolver.query(uri, fields, null, null, null)?.use { cursor ->
            if (cursor.extras?.getBoolean(DocumentsContract.EXTRA_LOADING) == true) {
                throw IOException("The selected folder is still loading")
            }
            val modified = cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED)
            val size = cursor.getColumnIndex(Document.COLUMN_SIZE)
            buildList {
                while (cursor.moveToNext()) {
                    add(SafDocument(
                        DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0)),
                        cursor.getString(1),
                        cursor.getString(2) == Document.MIME_TYPE_DIR,
                        if (modified >= 0 && !cursor.isNull(modified)) cursor.getLong(modified) else null,
                        if (size >= 0 && !cursor.isNull(size)) cursor.getLong(size) else null,
                    ))
                }
            }
        } ?: throw IOException("Could not open the selected folder")
    }

    private fun readUri(uri: Uri): ByteArray = resolver.openInputStream(uri)?.use { it.readBytes() }
        ?: throw IOException("Could not read the selected document")

    private fun createDocument(parent: Uri, mime: String, name: String): Uri =
        DocumentsContract.createDocument(resolver, parent, mime, name)
            ?: throw IOException("The folder provider could not create $name")

    private fun rename(uri: Uri, name: String): Uri = DocumentsContract.renameDocument(resolver, uri, name)
        ?: throw IOException("The folder provider could not rename $name")

    private companion object {
        val editableFolders = setOf("workouts", "programs")
        val editableRootFiles = setOf(CoachProfile.path, CustomExerciseStore.path)
        const val editBackupPrefix = ".syntax-edit-backup-"

        fun isEditableFile(parts: List<String>): Boolean = when (parts.size) {
            1 -> parts[0] in editableRootFiles
            2 -> parts[0] in editableFolders && !parts[1].startsWith('.') && parts[1].endsWith(".md")
            else -> false
        }
    }
}
