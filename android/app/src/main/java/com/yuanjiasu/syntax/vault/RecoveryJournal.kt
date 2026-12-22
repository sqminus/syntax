package com.yuanjiasu.syntax.vault

import com.yuanjiasu.syntax.domain.ActiveExerciseLayout
import com.yuanjiasu.syntax.domain.ActiveSuperset
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.ActiveWorkoutFile
import com.yuanjiasu.syntax.domain.DistanceUnit
import com.yuanjiasu.syntax.domain.ExerciseDraft
import com.yuanjiasu.syntax.domain.SetInput
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.VaultDay
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.WorkoutSdk
import com.yuanjiasu.syntax.domain.objects
import com.yuanjiasu.syntax.domain.sessionNote
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.file.Files
import java.time.Instant

class RecoveryJournal(
    private val directory: File,
    private val sdk: WorkoutSdk,
    private val stagedDirectory: File? = null,
) {
    private fun file(vaultId: String) = File(directory, vaultId.bytes().digest() + ".json")

    private fun stagedFile(vaultId: String) = stagedDirectory?.resolve(vaultId.bytes().digest() + ".draft")

    // A first-log checkpoint is authoritative even if the process stopped before removing the draft.
    internal fun loadDraft(vaultId: String): ActiveWorkout? = load(vaultId) ?: readStaged(vaultId)

    // A malformed private draft must not block opening a vault or committing a valid first set.
    // Leave unrecognized files untouched. Regular recovery failures still surface to the caller.
    private fun readStaged(vaultId: String): ActiveWorkout? {
        val draft = stagedFile(vaultId) ?: return null
        return try {
            read(draft, vaultId, staged = true)
        } catch (_: Exception) {
            null
        }
    }

    fun load(vaultId: String): ActiveWorkout? = read(file(vaultId), vaultId, staged = false)

    private fun read(file: File, vaultId: String, staged: Boolean): ActiveWorkout? {
        if (!file.isFile) return null
        val data = JSONObject(file.readBytes().utf8())
        check(data.getInt("version") == 1 && data.getString("vault") == vaultId)
        check(data.optBoolean("staged") == staged)
        val document = sdk.parse(data.getString("markdown"))
        if (staged) {
            check(data.has("firstLog") && data.isNull("firstLog") && data.isNull("finished") && !data.has("vaultBase"))
            check(document.exercises.all { it.sets.isEmpty() })
        }
        val exercises = data.getJSONArray("exercises").objects().map { exercise ->
            ExerciseDraft(
                id = exercise.getString("id"),
                mode = SetMode.valueOf(exercise.getString("mode")),
                target = exercise.optionalString("target"),
                distanceUnit = exercise.optionalString("distanceUnit")?.let(DistanceUnit::valueOf),
                rows = exercise.getJSONArray("rows").objects().map {
                    SetInput(it.getString("id"), it.getString("first"), it.getString("second"),
                        it.getBoolean("warmup"), it.optBoolean("firstEntered"), it.optBoolean("secondEntered"),
                        it.optString("distance"), it.optionalString("massUnit")?.let(WeightUnit::valueOf),
                        it.optionalString("distanceUnit")?.let(DistanceUnit::valueOf),
                        it.optDouble("rpe").takeIf(Double::isFinite), it.optionalString("note"))
                },
            )
        }
        check(exercises.size == document.exercises.size)
        val finish = data.optionalString("finished")?.let(Instant::parse)
        return ActiveWorkout(
            id = data.getString("id"),
            vaultId = vaultId,
            startedAt = when {
                data.has("firstLog") -> data.optionalString("firstLog")?.let(Instant::parse)
                finish != null || document.exercises.any { it.sets.isNotEmpty() } ->
                    data.optionalString("started")?.let(Instant::parse)
                else -> null
            },
            date = VaultDay.require(data.getString("date")),
            path = data.getString("path"),
            document = document,
            exercises = exercises,
            nextDigest = data.optionalString("next"),
            scheduleDate = data.optionalString("schedule"),
            scheduleRevision = data.optionalString("scheduleRevision"),
            finishAt = finish,
            file = when {
                staged -> ActiveWorkoutFile.Staged
                data.has("vaultBase") -> ActiveWorkoutFile.Checkpoint(data.optionalString("vaultBase"))
                else -> ActiveWorkoutFile.LegacyJournal
            },
            inputUnit = WeightUnit.valueOf(data.optString("inputUnit", WeightUnit.Kg.name)),
            layout = (data.optJSONObject("layout")?.readLayout() ?: ActiveExerciseLayout())
                .reconcile(exercises.map { it.id }),
        )
    }

    // A staged workout must never enter the regular recovery log or generate a vault revision.
    internal fun remember(workout: ActiveWorkout) {
        if (!workout.isStaged) return save(workout)
        val target = stagedFile(workout.vaultId) ?: return
        require(workout.startedAt == null && workout.finishAt == null && !workout.canFinish)
        if (workout.exercises.isEmpty() && workout.title == "Workout" && workout.document.sessionNote == null) {
            discardStaged(workout)
            return
        }
        val data = encode(workout).put("staged", true)
        durableWrite(target, data.toString().bytes(), replace = true)
    }

    internal fun discardStaged(workout: ActiveWorkout) {
        val target = stagedFile(workout.vaultId) ?: return
        if (readStaged(workout.vaultId)?.id != workout.id) return
        if (Files.deleteIfExists(target.toPath())) syncDirectory(checkNotNull(target.parentFile))
    }

    fun save(workout: ActiveWorkout) {
        durableWrite(file(workout.vaultId), encode(workout).toString().bytes(), replace = true)
        discardStaged(workout)
    }

    private fun encode(workout: ActiveWorkout): JSONObject =
        JSONObject()
            .put("version", 1)
            .put("id", workout.id)
            .put("vault", workout.vaultId)
            .put("firstLog", workout.startedAt?.toString() ?: JSONObject.NULL)
            .put("layout", workout.layout.toJson())
            .put("vaultBase", (workout.file as? ActiveWorkoutFile.Checkpoint)?.let {
                it.expectedDigest ?: JSONObject.NULL
            })
            .put("date", VaultDay.format(workout.date))
            .put("path", workout.path)
            .put("markdown", workout.document.formatted)
            .put("next", workout.nextDigest)
            .put("schedule", workout.scheduleDate)
            .put("scheduleRevision", workout.scheduleRevision)
            .put("finished", workout.finishAt?.toString())
            .put("inputUnit", workout.inputUnit.name)
            .put("exercises", JSONArray(workout.exercises.map { exercise ->
                JSONObject().put("id", exercise.id).put("mode", exercise.mode.name).put("target", exercise.target)
                    .put("distanceUnit", exercise.distanceUnit?.name)
                    .put("rows", JSONArray(exercise.rows.map { row ->
                        JSONObject().put("id", row.id).put("first", row.first).put("second", row.second)
                            .put("warmup", row.warmup).put("firstEntered", row.firstEntered)
                            .put("secondEntered", row.secondEntered).put("distance", row.distance)
                            .put("massUnit", row.massUnit?.name).put("distanceUnit", row.distanceUnit?.name)
                            .put("rpe", row.rpe).put("note", row.note)
                    }))
            }))

    fun clear(vaultId: String) {
        // Retry cleanup for an interrupted transition before dropping the authoritative journal.
        if (stagedFile(vaultId)?.isFile == true) load(vaultId)?.let(::discardStaged)
        if (Files.deleteIfExists(file(vaultId).toPath())) syncDirectory(directory)
    }

    private fun JSONObject.readLayout(): ActiveExerciseLayout = ActiveExerciseLayout(
        order = strings("order"),
        collapsed = strings("collapsed").toSet(),
        focused = optionalString("focused"),
        supersets = optJSONArray("supersets")?.objects()?.map {
            ActiveSuperset(it.strings("members"), it.strings("roundDone").toSet())
        }.orEmpty(),
        next = optionalString("next"),
        autoAdvance = optBoolean("autoAdvance"),
    )

    private fun ActiveExerciseLayout.toJson(): JSONObject = JSONObject()
        .put("order", JSONArray(order))
        .put("collapsed", JSONArray(collapsed))
        .put("focused", focused)
        .put("supersets", JSONArray(supersets.map { group ->
            JSONObject().put("members", JSONArray(group.members)).put("roundDone", JSONArray(group.roundDone))
        }))
        .put("next", next)
        .put("autoAdvance", autoAdvance)

    private fun JSONObject.strings(key: String): List<String> {
        val values = optJSONArray(key) ?: return emptyList()
        return List(values.length()) { index -> values.getString(index) }
    }

    private fun JSONObject.optionalString(key: String): String? =
        if (isNull(key)) null else getString(key)
}
