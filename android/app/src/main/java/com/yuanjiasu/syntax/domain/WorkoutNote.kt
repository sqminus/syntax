package com.yuanjiasu.syntax.domain

import com.yuanjiasu.syntax.sdk.DocumentView

internal fun workoutNoteMarkdown(note: String?): String =
    note.orEmpty().lineSequence().map(String::trim).filter(String::isNotEmpty)
        .joinToString("") { "> $it\n" }

val DocumentView.sessionNote: String?
    get() {
        val notes = mutableListOf<String>()
        var fence: String? = null
        for (line in formatted.lineSequence().map(String::trim)) {
            val marker = fence
            if (marker != null) {
                if (line.startsWith(marker) && line.all { it == marker.first() || it.isWhitespace() }) {
                    fence = null
                }
            } else if (line.startsWith('`') || line.startsWith('~')) {
                fence = line.takeWhile { it == line.first() }.takeIf { it.length >= 3 }
            } else if (line == "---") {
                break
            } else if (line.startsWith("> ")) {
                notes += line.removePrefix("> ").trim()
            }
        }
        return notes.joinToString("\n").ifEmpty { null }
    }
