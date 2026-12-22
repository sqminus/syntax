package com.yuanjiasu.syntax.vault

internal data class CoachProfile(val text: String, val digest: String?) {
    companion object {
        const val path = "coach.md"
        private const val template = "# Coach\n\n## Goals\n\n## Injuries\n\n## Equipment\n\n## Schedule\n"

        fun load(storage: VaultStorage): CoachProfile {
            val bytes = storage.read(path) ?: return CoachProfile(template, null)
            return CoachProfile(bytes.utf8(), bytes.digest())
        }

        fun save(storage: VaultStorage, text: String, expected: String?) {
            storage.writeRevision(path, text.bytes(), expected)
        }
    }
}
