package com.yuanjiasu.syntax.vault

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption.NOFOLLOW_LINKS
import java.nio.file.attribute.BasicFileAttributes

class FileVaultStorage(root: File) : VaultStorage {
    private val root = root.canonicalFile
    override val id = "internal"
    override val label = "Internal vault"

    @Synchronized
    override fun list(directory: String): List<String> =
        files(directory).map { "$directory/${it.name}" }

    @Synchronized
    override fun snapshotEntries(directory: String): List<VaultFile> = files(directory).map { entry ->
        val path = "$directory/${entry.name}"
        val version = try {
            val attrs = Files.readAttributes(entry.toPath(), BasicFileAttributes::class.java, NOFOLLOW_LINKS)
            if (attrs.isRegularFile) VaultFileVersion(attrs.lastModifiedTime(), attrs.size(), attrs.fileKey())
            else null
        } catch (_: IOException) {
            null
        }
        VaultFile(path, version) { read(path) }
    }

    private fun files(directory: String): List<File> {
        val dir = file(directory)
        if (!dir.exists()) return emptyList()
        return dir.listFiles()?.filter { Files.isRegularFile(it.toPath(), NOFOLLOW_LINKS) }
            ?.sortedBy { it.name }
            ?: throw IOException("Could not list $directory")
    }

    @Synchronized
    override fun read(path: String): ByteArray? {
        val file = file(path)
        return if (file.exists()) file.readBytes() else null
    }

    @Synchronized
    override fun create(path: String, bytes: ByteArray) {
        durableWrite(file(path), bytes, replace = false)
    }

    @Synchronized
    override fun replace(path: String, bytes: ByteArray, expected: String) {
        if (read(path)?.digest() != expected) throw VaultConflict(path)
        durableWrite(file(path), bytes, replace = true)
    }

    @Synchronized
    override fun archive(path: String, archive: String, expected: String): ArchiveResult {
        val source = file(path)
        val target = file(archive)
        require(source.parentFile == target.parentFile)
        val backup = read(archive)
        val current = read(path)
        if (backup != null && backup.digest() != expected) throw VaultConflict(archive)
        if (current == null) return if (backup != null) ArchiveResult.ARCHIVED else ArchiveResult.MISSING
        if (current.digest() != expected) return ArchiveResult.CHANGED
        if (backup == null) create(archive, current)
        if (read(path)?.digest() != expected) return ArchiveResult.CHANGED
        Files.delete(source.toPath())
        syncDirectory(checkNotNull(source.parentFile))
        return ArchiveResult.ARCHIVED
    }

    private fun file(path: String): File = segments(path).fold(root) { parent, name ->
        File(parent, name).also { require(!Files.isSymbolicLink(it.toPath())) }
    }
}
