package com.yuanjiasu.syntax.vault

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.attribute.FileTime
import java.nio.file.LinkOption.NOFOLLOW_LINKS
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.READ
import java.security.MessageDigest

interface VaultStorage {
    val id: String
    val label: String
    fun list(directory: String): List<String>
    fun snapshotEntries(directory: String): List<VaultFile> =
        list(directory).map { path -> VaultFile(path, null) { read(path) } }
    fun read(path: String): ByteArray?
    fun create(path: String, bytes: ByteArray)
    fun replace(path: String, bytes: ByteArray, expected: String)
    fun archive(path: String, archive: String, expected: String): ArchiveResult
}

data class VaultFileVersion(val lastModified: FileTime, val size: Long, val identity: Any? = null)

class VaultFile(val path: String, val version: VaultFileVersion?, val read: () -> ByteArray?)

enum class ArchiveResult { ARCHIVED, MISSING, CHANGED }

class VaultConflict(path: String) : IOException("The vault file changed or already exists: $path")

fun ByteArray.utf8(): String = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(this)).toString()
fun String.bytes(): ByteArray = toByteArray(StandardCharsets.UTF_8)
fun ByteArray.digest(): String = MessageDigest.getInstance("SHA-256").digest(this)
    .joinToString("") { "%02x".format(it) }

internal fun segments(path: String): List<String> = path.split('/').also { parts ->
    require(parts.none { it.isEmpty() || it == "." || it == ".." || '\u0000' in it || '\\' in it })
}

internal fun durableWrite(target: File, bytes: ByteArray, replace: Boolean) {
    val parent = checkNotNull(target.parentFile)
    if (!parent.mkdirs() && !parent.isDirectory) throw IOException("Could not open ${parent.name}")
    val temporary = Files.createTempFile(parent.toPath(), ".syntax-", ".tmp")
    try {
        FileOutputStream(temporary.toFile()).use {
            it.write(bytes)
            it.fd.sync()
        }
        // WHY: App-private vault writes are serialized. Android's app sandbox forbids hard links.
        if (!replace && Files.exists(target.toPath(), NOFOLLOW_LINKS)) throw VaultConflict(target.name)
        Files.move(temporary, target.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
        syncDirectory(parent)
    } finally {
        Files.deleteIfExists(temporary)
    }
}

internal fun syncDirectory(directory: File) {
    FileChannel.open(directory.toPath(), READ).use { it.force(true) }
}
