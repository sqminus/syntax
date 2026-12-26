package com.yuanjiasu.syntax.vault

import android.content.Context
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.time.LocalDate
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** One vault file to archive: its vault-relative path and a way to open it. */
class VaultZipEntry(val path: String, val open: () -> InputStream?)

/** Writes the whole vault folder into a zip so it can be backed up or moved elsewhere. */
object VaultZipExporter {
    const val EXPORT_DIRECTORY = "exports"

    fun archiveName(day: LocalDate): String = "Syntax Vault $day.zip"

    fun write(entries: Sequence<VaultZipEntry>, output: OutputStream): Int {
        var count = 0
        ZipOutputStream(output).use { zip ->
            entries.forEach { entry ->
                val input = entry.open() ?: throw IOException("Could not open ${entry.path} for export")
                input.use {
                    zip.putNextEntry(ZipEntry(entry.path))
                    it.copyTo(zip)
                    zip.closeEntry()
                }
                count++
            }
        }
        return count
    }

    fun export(entries: Sequence<VaultZipEntry>, cacheDir: File, day: LocalDate = LocalDate.now()): File {
        val directory = File(cacheDir, EXPORT_DIRECTORY).apply { mkdirs() }
        directory.listFiles()?.forEach { it.delete() }
        val target = File(directory, archiveName(day))
        try {
            target.outputStream().use { write(entries, it) }
        } catch (error: Throwable) {
            target.delete()
            throw error
        }
        return target
    }

    fun fileEntries(root: File): Sequence<VaultZipEntry> =
        root.walkTopDown().filter { it.isFile }.map { file ->
            VaultZipEntry(file.relativeTo(root).invariantSeparatorsPath) { file.inputStream() }
        }

    fun documentEntries(context: Context, tree: Uri): Sequence<VaultZipEntry> {
        val root = DocumentFile.fromTreeUri(context, tree) ?: return emptySequence()
        return documentFiles(root, "").map { (path, file) ->
            VaultZipEntry(path) { context.contentResolver.openInputStream(file.uri) }
        }
    }

    private fun documentFiles(folder: DocumentFile, prefix: String): Sequence<Pair<String, DocumentFile>> =
        folder.listFiles().asSequence().flatMap { child ->
            val name = child.name ?: return@flatMap emptySequence()
            when {
                child.isDirectory -> documentFiles(child, "$prefix$name/")
                child.isFile -> sequenceOf("$prefix$name" to child)
                else -> emptySequence()
            }
        }
}
