package com.yuanjiasu.syntax.vault

import com.yuanjiasu.syntax.domain.CustomExerciseDraft
import com.yuanjiasu.syntax.domain.exerciseKey
import com.yuanjiasu.syntax.domain.strings
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

internal class CustomExerciseStore(private val storage: VaultStorage) {
    fun save(draft: CustomExerciseDraft, previousName: String?, expected: String?): String {
        val file = read(expected)
        val rows = file.rows
        val index = previousName?.let { find(rows, it) }
        val name = draft.name.trim().replace(Regex("\\s+"), " ")
        val key = name.exerciseKey()
        val id = identifier(name)
        require(key.isNotEmpty() && (index != null || id.isNotEmpty())) { "Enter a valid exercise name." }
        require(draft.kind.acceptsPrimaryMuscles(draft.primary)) {
            "Choose a primary muscle."
        }
        val row = index?.let(rows::getJSONObject) ?: JSONObject().put("id", id)
        val rowId = row.optString("id")
        require((0 until rows.length()).none { offset ->
            if (offset == index) false else {
                val other = rows.getJSONObject(offset)
                val otherName = other.optString("name")
                otherName.exerciseKey() == key ||
                    (rowId.isNotBlank() && other.optString("id").ifBlank { identifier(otherName) } == rowId) ||
                    other.optJSONArray("aliases")?.strings()?.any { it.exerciseKey() == key } == true
            }
        }) { "An exercise with that name already exists." }
        update(row, draft, name, previousName)
        if (index == null) rows.put(row)
        storage.writeRevision(path, file.bytes(), expected)
        return name
    }

    fun delete(name: String, expected: String?) {
        val file = read(expected)
        file.rows.remove(find(file.rows, name))
        storage.writeRevision(path, file.bytes(), expected)
    }

    private fun read(expected: String?): CustomFile {
        val current = storage.read(path)
        if (current?.digest() != expected) throw VaultConflict(path)
        if (current == null || current.isEmpty()) return CustomFile(JSONArray())
        val source = JSONTokener(current.utf8())
        val value = source.nextValue()
        val rows = when (value) {
            is JSONArray -> value
            is JSONObject -> value.getJSONArray("exercises")
            else -> error("Invalid exercises.json.")
        }
        require(source.nextClean() == '\u0000' && (0 until rows.length()).all { rows.optJSONObject(it) != null }) {
            "Invalid exercises.json."
        }
        return CustomFile(rows, value as? JSONObject)
    }

    private fun find(rows: JSONArray, name: String): Int {
        val matches = (0 until rows.length()).filter { rows.getJSONObject(it).optString("name").exerciseKey() == name.exerciseKey() }
        return matches.singleOrNull() ?: throw VaultConflict(path)
    }

    private fun update(row: JSONObject, draft: CustomExerciseDraft, name: String, previousName: String?) {
        if (previousName != null && name.exerciseKey() != previousName.exerciseKey()) {
            val aliases = row.optJSONArray("aliases")?.strings().orEmpty()
            row.put("aliases", JSONArray((aliases + previousName).distinctBy(String::exerciseKey)))
        }
        listOf("primary", "primaryMuscle", "secondary", "group").forEach(row::remove)
        row.put("custom", true)
            .put("name", name)
            .put("type", draft.kind.token)
            .put("trackingMode", draft.mode.trackingMode)
            .put("primaryMuscles", JSONArray(draft.primary))
            .put("secondaryMuscles", JSONArray(draft.secondary))
            .put("equipment", JSONArray(draft.equipment))
        if (draft.instructions.isEmpty()) row.remove("instructions")
        else row.put("instructions", JSONArray(draft.instructions))
    }

    private data class CustomFile(val rows: JSONArray, val wrapper: JSONObject? = null) {
        fun bytes() = (wrapper?.toString(2) ?: rows.toString(2)).bytes()
    }

    companion object {
        const val path = "exercises.json"

        private fun identifier(name: String) = name.exerciseKey().replace(Regex("[^a-z0-9]+"), "-").trim('-')
    }
}
