package com.yuanjiasu.syntax.vault

import java.nio.file.attribute.FileTime

internal data class SafDocument<Handle>(
    val uri: Handle,
    val name: String,
    val directory: Boolean,
    val modified: Long?,
    val size: Long?,
)

internal fun <Handle : Any> safSnapshotEntries(
    directory: String,
    children: () -> List<SafDocument<Handle>>,
    read: (Handle) -> ByteArray?,
): List<VaultFile> = children().groupBy { it.name }.mapNotNull { (name, matches) ->
    if (matches.all { it.directory }) return@mapNotNull null
    val path = "$directory/$name"
    val entry = matches.singleOrNull()
    if (entry == null) {
        VaultFile(path, null) { throw VaultConflict(path) }
    } else {
        val version = entry.modified?.takeIf { it > 0 }?.let { modified ->
            entry.size?.takeIf { it >= 0 }?.let { VaultFileVersion(FileTime.fromMillis(modified), it, entry.uri) }
        }
        VaultFile(path, version) { read(entry.uri) }
    }
}.sortedBy { it.path }
