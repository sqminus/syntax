package com.yuanjiasu.syntax.domain

data class ActiveSuperset(
    val members: List<String>,
    val roundDone: Set<String> = emptySet(),
)

data class ActiveExerciseLayout(
    val order: List<String> = emptyList(),
    val collapsed: Set<String> = emptySet(),
    val focused: String? = null,
    val supersets: List<ActiveSuperset> = emptyList(),
    val next: String? = null,
    val autoAdvance: Boolean = false,
) {
    fun orderedIds(ids: List<String>): List<String> {
        val present = ids.toSet()
        val saved = order.filter(present::contains).distinct()
        return saved + ids.filterNot(saved.toSet()::contains)
    }

    fun reconcile(ids: List<String>): ActiveExerciseLayout {
        val valid = ids.toSet()
        val grouped = mutableSetOf<String>()
        val groups = supersets.mapNotNull { group ->
            val members = group.members.distinct().filter { it in valid && it !in grouped }
            if (members.size < 2) null else {
                grouped.addAll(members)
                ActiveSuperset(members, group.roundDone.intersect(members.toSet()))
            }
        }
        return copy(order = order.filter(valid::contains).distinct(), collapsed = collapsed.intersect(valid),
            focused = focused?.takeIf(valid::contains), supersets = groups, next = next?.takeIf(grouped::contains))
    }

    fun focus(id: String): ActiveExerciseLayout =
        copy(focused = id, collapsed = collapsed - id, next = next?.takeUnless { it == id })

    fun toggleCollapsed(id: String): ActiveExerciseLayout =
        copy(collapsed = if (id in collapsed) collapsed - id else collapsed + id)

    fun groupOf(id: String): ActiveSuperset? = supersets.firstOrNull { id in it.members }

    fun position(id: String): String? {
        val groupIndex = supersets.indexOfFirst { id in it.members }
        if (groupIndex < 0) return null
        val prefix = if (groupIndex < 26) ('A' + groupIndex).toString() else "G${groupIndex + 1}-"
        return prefix + (supersets[groupIndex].members.indexOf(id) + 1)
    }

    fun configureGroup(previous: List<String>, members: List<String>, advance: Boolean): ActiveExerciseLayout {
        val changed = (previous + members).toSet()
        val originalIndex = supersets.indexOfFirst { it.members == previous }
        val retained = supersets.mapNotNull { group ->
            val remaining = group.members.filterNot(changed::contains)
            if (remaining.size < 2) null else ActiveSuperset(remaining, group.roundDone.intersect(remaining.toSet()))
        }.toMutableList()
        if (members.size >= 2) {
            val insertion = if (originalIndex < 0) retained.size else originalIndex.coerceAtMost(retained.size)
            retained.add(insertion, ActiveSuperset(members))
        }
        return copy(supersets = retained, next = next?.takeUnless(changed::contains), autoAdvance = advance)
    }

    fun recordSet(id: String, warmup: Boolean, pending: Set<String>): SupersetProgress {
        val group = groupOf(id) ?: return SupersetProgress(copy(next = null), rest = true)
        if (warmup) return SupersetProgress(this, rest = true)
        val active = group.members.filter { it == id || it in pending }
        val done = group.roundDone + id
        val rest = active.all(done::contains)
        val rotated = group.members.dropWhile { it != id }.drop(1) + group.members.takeWhile { it != id } + id
        val remaining = rotated.firstOrNull { it in pending && (rest || it !in done) }
        val updated = group.copy(roundDone = if (rest) emptySet() else done)
        val layout = copy(supersets = supersets.map { if (it == group) updated else it }, next = remaining)
        return SupersetProgress(if (autoAdvance && remaining != null) layout.focus(remaining) else layout, rest)
    }
}

data class SupersetProgress(val layout: ActiveExerciseLayout, val rest: Boolean)
