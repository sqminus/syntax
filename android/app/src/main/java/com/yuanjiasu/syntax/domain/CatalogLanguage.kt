package com.yuanjiasu.syntax.domain

import org.json.JSONObject
import java.security.MessageDigest
import java.text.Normalizer
import java.util.Locale

/** Read-only presentation data. Neither translations nor search aliases enter vault lookup. */
internal class CatalogLanguage private constructor(
    private val entries: Map<String, Translation>,
    private val terms: Map<String, String>,
) {
    private data class Translation(val name: String, val aliases: List<String>, val steps: List<String>?)

    private fun translation(exercise: Exercise) =
        if (exercise.custom) null else entries[exercise.catalogId]

    fun name(exercise: Exercise) = translation(exercise)?.name ?: exercise.name

    fun instructions(exercise: Exercise) =
        translation(exercise)?.steps?.takeIf { it.size == exercise.instructions.size } ?: exercise.instructions

    fun group(token: String) = terms["group.$token"] ?: token.replaceFirstChar(Char::titlecase)

    fun equipment(exercise: Exercise) = exercise.equipment.split(", ").joinToString(", ") {
        terms["equipment.$it"] ?: it
    }

    fun index(exercises: List<Exercise>): ExerciseSearchIndex = ExerciseSearchIndex(exercises) { exercise ->
        val entry = translation(exercise)
        val labels = (exercise.primary + exercise.secondary).mapNotNull { terms["muscle.$it"] }
        ExerciseSearchIndex.Row(exercise, entry?.name, entry?.aliases.orEmpty(),
            labels + group(exercise.group) + equipment(exercise))
    }

    companion object {
        val English = CatalogLanguage(emptyMap(), emptyMap())

        /** Asset names are fixed at build time. Validate exact bytes before reading any labels. */
        fun load(locale: String, catalog: ByteArray, read: (String) -> ByteArray): CatalogLanguage {
            if (locale == "en") return English
            return try {
                val base = "exercise-l10n-$locale"
                fun decode(bytes: ByteArray) = JSONObject(bytes.decodeToString()).apply {
                    require(getInt("schema") == 1 && getString("locale") == locale)
                }
                val manifest = decode(read("$base.manifest.json"))
                require(manifest.getString("catalogSha256") == catalog.sha256())
                val bytes = read("$base.json")
                require(manifest.getString("packSha256") == bytes.sha256())
                val pack = decode(bytes)
                val translations = pack.getJSONObject("exercises")
                val labels = pack.getJSONObject("terms")
                CatalogLanguage(translations.keys().asSequence().associateWith { id ->
                    val value = translations.getJSONObject(id)
                    Translation(value.label("name"), value.optJSONArray("aliases")?.strings().orEmpty(),
                        value.optJSONArray("instructions")?.strings()?.takeIf { steps -> steps.all(String::isNotBlank) })
                }, labels.keys().asSequence().associateWith { labels.label(it) })
            } catch (_: Exception) {
                English
            }
        }

        private fun JSONObject.label(key: String) = (get(key) as String).also { require(it.isNotBlank()) }
        private fun ByteArray.sha256() = MessageDigest.getInstance("SHA-256").digest(this)
            .joinToString("") { "%02x".format(Locale.ROOT, it) }
    }
}

/** Holds original objects; normalization applies exclusively to search fields. */
internal class ExerciseSearchIndex(exercises: List<Exercise>, build: (Exercise) -> Row) {
    internal class Row(val exercise: Exercise, translation: String?, aliases: List<String>, terms: List<String>) {
        val names = listOfNotNull(exercise.name, translation).map(String::searchKey)
        val translatedAliases = aliases.map(String::searchKey)
        val existingAliases = exercise.aliases.map(String::searchKey)
        val fields = names + existingAliases + translatedAliases +
            (terms + exercise.primary + exercise.secondary + exercise.group + exercise.equipment).map(String::searchKey)
    }

    private val rows = exercises.map(build)

    fun containsNameOrAlias(query: String): Boolean {
        val key = query.searchKey()
        return rows.any { key in it.names || key in it.existingAliases || key in it.translatedAliases ||
            (it.exercise.catalogId != null && abbreviations[key] == it.exercise.catalogId) }
    }

    fun search(query: String): List<Exercise> {
        val key = query.searchKey()
        val tokens = key.split(' ')
        val abbreviatedId = abbreviations[key]
        val englishTokens = tokens.filter { token -> token.all { it in 'a'..'z' } }
        val mixed = englishTokens.isNotEmpty() && tokens.any { token -> token.any { it.code > 127 } }
        val matches = if (key.isBlank()) rows else rows.filter { row ->
            (abbreviatedId != null && abbreviatedId == row.exercise.catalogId) ||
                tokens.all { token -> row.fields.any { it.contains(token) } }
        }.sortedBy { row ->
            // Keep legacy alias and partial match order stable.
            when {
                key in row.names -> 0
                key in row.translatedAliases || (abbreviatedId != null && abbreviatedId == row.exercise.catalogId) -> 1
                mixed && englishTokens.any { row.names.first().startsWith(it) } -> 2
                else -> 3
            }
        }
        return matches.map { it.exercise }
    }
}

// Exact search shortcuts only. Do not register them as persisted exercise aliases.
private val abbreviations = mapOf(
    "bp" to "bench-press", "ohp" to "overhead-press", "rdl" to "romanian-deadlift",
    "sldl" to "romanian-deadlift", "dl" to "deadlift", "cgbp" to "close-grip-bench-press",
    "fs" to "front-squat", "bss" to "bulgarian-split-squat", "pu" to "pull-up",
)

private val whitespace = Regex("\\s+")
private fun String.searchKey() = Normalizer.normalize(this, Normalizer.Form.NFKC)
    .trim().lowercase(Locale.ROOT).replace(whitespace, " ")
