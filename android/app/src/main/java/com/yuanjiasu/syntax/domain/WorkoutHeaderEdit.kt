package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.DocumentView
import com.yuanjiasu.syntax.sdk.EditabilityView
import com.yuanjiasu.syntax.sdk.HeadingView
import java.time.LocalDate

/**
 * Line edits the SDK has no command for. Each one re-parses the result and is rejected unless
 * everything outside the edited part reads back exactly as before.
 */
sealed interface WorkoutHeaderEdit {
    data class Note(val text: String?) : WorkoutHeaderEdit
    data class Date(val day: LocalDate) : WorkoutHeaderEdit
    /** Rewrites an existing `duration:` line in the SDK's own `<seconds>s` form. */
    data class Duration(val seconds: Long) : WorkoutHeaderEdit

    fun apply(source: String, sdk: WorkoutSdk): DocumentView {
        val before = sdk.parse(source)
        require(before.editability != EditabilityView.READ_ONLY) { "This workout is read-only." }
        val lines = HeaderLines(source)
        var heading = before.heading
        var note = before.sessionNote
        var metadata = before.metadata
        when (this) {
            is Note -> {
                val markdown = workoutNoteMarkdown(text)
                note = markdown.lineSequence().filter { it.isNotEmpty() }
                    .joinToString("\n") { it.removePrefix("> ") }.ifEmpty { null }
                lines.replace(lines.noteOffsets(), markdown, lines.noteSlot)
            }
            is Date -> {
                val title = before.heading?.title.orEmpty()
                val line = if (title.isEmpty()) "# $day" else "# $day $title"
                val offsets = lines.headerOffsets { it.startsWith("# ") || it == "#" }
                lines.replace(offsets, "$line\n", 0)
                heading = HeadingView(day.toString(), title)
            }
            is Duration -> {
                val offsets = lines.durationOffsets()
                require(offsets.size == 1) { "This workout has no single duration line to change." }
                val key = lines.fragments[offsets.single()].substringBefore(':').trim()
                lines.replace(offsets, "$key: ${seconds}s\n", 0)
                metadata = metadata.map { if (it.key == key) it.copy(value = "${seconds}s") else it }
            }
        }
        val after = sdk.parse(lines.text)
        check(after.editability == before.editability && after.heading == heading &&
            after.metadata == metadata && after.exercises == before.exercises && after.sessionNote == note) {
            "Could not update this workout without changing other lines."
        }
        return after
    }
}

/** Moves exercise blocks together, keeping the text between their slots in place. */
internal fun reorderExercises(source: String, sdk: WorkoutSdk, order: List<Int>): DocumentView {
    val before = sdk.parse(source)
    require(before.editability == EditabilityView.EDITABLE) { "This workout is read-only." }
    val positions = before.exercises.indices
    require(order.size == before.exercises.size && order.toSet() == positions.toSet()) {
        "The exercise list changed. Reopen Arrange to try again."
    }
    if (order == positions.toList()) return before
    val lines = HeaderLines(source).fragments
    val starts = mutableListOf<Int>()
    for (exercise in before.exercises) {
        val begin = (starts.lastOrNull() ?: -1) + 1
        val found = (begin until lines.size).firstOrNull { index ->
            val clean = lines[index].trim()
            val level = clean.takeWhile { it == '#' }.length
            level == exercise.level.toInt() && clean.drop(level).trim() == exercise.rawHeading.trim()
        }
        checkNotNull(found) { "Could not find ${exercise.name} in this workout." }
        starts += found
    }
    val blocks = starts.mapIndexed { index, start ->
        val limit = starts.getOrNull(index + 1) ?: lines.size
        var end = start + 1
        while (end < limit && isSetLine(lines[end])) end++
        while (end > start + 1 && lines[end - 1].isBlank()) end--
        start until end
    }
    val rebuilt = StringBuilder()
    var cursor = 0
    blocks.forEachIndexed { slot, range ->
        while (cursor < range.first) rebuilt.append(lines[cursor++])
        val moved = blocks[order[slot]]
        moved.forEach { rebuilt.append(lines[it]) }
        val needsLineBreak = range.last < lines.lastIndex || source.endsWith("\n")
        if (needsLineBreak && !rebuilt.endsWith("\n")) {
            rebuilt.append(if (lines[range.last].endsWith("\r\n")) "\r\n" else "\n")
        }
        if (!needsLineBreak && rebuilt.endsWith("\n")) {
            rebuilt.setLength(rebuilt.length - if (rebuilt.endsWith("\r\n")) 2 else 1)
        }
        cursor = range.last + 1
    }
    while (cursor < lines.size) rebuilt.append(lines[cursor++])
    val after = sdk.parse(rebuilt.toString())
    val expected = order.mapIndexed { slot, position ->
        before.exercises[position].copy(index = before.exercises[slot].index)
    }
    check(after.heading == before.heading && after.metadata == before.metadata &&
        after.sessionNote == before.sessionNote && after.editability == before.editability &&
        after.exercises == expected) {
        "Could not reorder this workout without changing other lines."
    }
    return after
}

private fun isSetLine(line: String): Boolean {
    val clean = line.trim()
    return clean.isEmpty() || clean.startsWith("- ") || clean.startsWith("* ") ||
        (line.startsWith(" ") || line.startsWith("\t")) && !clean.startsWith(">")
}

private class HeaderLines(source: String) {
    val fragments: MutableList<String> = Regex("[^\n]*\n|[^\n]+$").findAll(source).map { it.value }.toMutableList()

    val text get() = fragments.joinToString("")

    /** Just after the last header line, so the blank line before the first exercise stays below the note. */
    val noteSlot: Int
        get() {
            var slot = headerEnd
            while (slot > 0 && fragments[slot - 1].isBlank()) slot--
            return slot
        }

    fun durationOffsets(): List<Int> = headerOffsets { line ->
        line.substringBefore(':', "").trim().equals("duration", true)
    }

    val headerEnd: Int
        get() = fragments.indexOfFirst { line ->
            val clean = line.trim()
            clean.startsWith("## ") || clean.startsWith("### ") || clean.startsWith("```") || clean == "---"
        }.takeIf { it >= 0 } ?: fragments.size

    fun headerOffsets(matching: (String) -> Boolean): List<Int> =
        (0 until headerEnd).filter { matching(fragments[it].trim()) }

    fun noteOffsets(): List<Int> {
        val offsets = mutableListOf<Int>()
        var fence: String? = null
        for ((offset, line) in fragments.withIndex()) {
            val clean = line.trim()
            val marker = fence
            if (marker != null) {
                if (clean.startsWith(marker) && clean.all { it == marker.first() || it.isWhitespace() }) fence = null
            } else if (clean.startsWith('`') || clean.startsWith('~')) {
                fence = clean.takeWhile { it == clean.first() }.takeIf { it.length >= 3 }
            } else if (clean == "---") {
                break
            } else if (clean == ">" || clean.startsWith("> ")) {
                offsets += offset
            }
        }
        return offsets
    }

    fun replace(offsets: List<Int>, markdown: String, defaultOffset: Int) {
        val insertion = offsets.firstOrNull() ?: defaultOffset
        offsets.asReversed().forEach { fragments.removeAt(it) }
        if (markdown.isEmpty()) return
        val needsBreak = insertion > 0 && !fragments[insertion - 1].endsWith("\n")
        fragments.add(insertion, (if (needsBreak) "\n" else "") + markdown)
    }
}
