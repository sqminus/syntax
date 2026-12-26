package com.yuanjiasu.syntax

import com.yuanjiasu.syntax.domain.*
import com.yuanjiasu.syntax.sdk.ScheduleStatusView
import com.yuanjiasu.syntax.vault.*
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException
import java.time.Instant
import java.time.LocalDate

/** Real SDK and disk: schedule.md and goals.md feed the calendar, Up Next, and finish. */
class VaultPlanningTest {
    @get:Rule val temp = TemporaryFolder()
    private val sdk = RustWorkoutSdk
    private val editor = ActiveWorkoutEditor(sdk)
    private val start = Instant.parse("2026-12-10T10:00:00Z")
    private val today = LocalDate.parse("2026-12-09")
    private lateinit var vault: FileVaultStorage
    private lateinit var journal: RecoveryJournal
    private lateinit var repo: VaultRepository

    private val goals = """
        # Goals

        ## 减脂 到 70kg
        id: cut-70
        status: active
        target_date: 2026-12-20
        target: 70kg
        current: 78kg

        每周三次有氧。

        ## Bench 100kg
        status: active
        target: 100kg

        ## Old goal
        status: archived
        target_date: 2026-12-21

    """.trimIndent()

    private val schedule = """
        # Schedule

        ## 2026-12-08 Easy run
        status: completed

        ## 2026-12-10 腿部训练
        goal: cut-70
        status: planned
        note: 慢下放

        - Back Squat | 5x5 @ 100kg
        - Plank

        ## 2026-12-12 Upper
        routine: upper-day
        status: planned

        ## 2026-12-14 Rest walk
        status: skipped

    """.trimIndent()

    @Before fun setup() {
        assumeTrue("Set SYNTAX_SDK_HOST_LIBS to the host SDK directory", !System.getenv("SYNTAX_SDK_HOST_LIBS").isNullOrBlank())
        vault = FileVaultStorage(temp.newFolder())
        journal = RecoveryJournal(temp.newFolder(), sdk)
        repo = VaultRepository(vault, sdk, journal)
    }

    @Test fun missingFilesReadAsEmpty() {
        val snapshot = repo.snapshot(today)
        assertEquals(VaultPlanning(), snapshot.planning)
        assertTrue(snapshot.sessions.isEmpty())
        assertNull(snapshot.upNext)
        assertTrue(snapshot.skipped.isEmpty())
    }

    @Test fun readsScheduleAndGoalsWithChineseTitles() {
        writePlanning()
        val planning = repo.snapshot(today).planning
        assertEquals(listOf("2026-12-08", "2026-12-10", "2026-12-12", "2026-12-14"), planning.schedule.map { it.date })
        assertEquals("腿部训练", planning.schedule[1].title)
        assertEquals("慢下放", planning.schedule[1].note)
        assertEquals(listOf("Back Squat", "Plank"), planning.schedule[1].exercises.map { it.name })
        assertEquals("减脂 到 70kg", planning.goals.first().title)
        assertEquals("每周三次有氧。", planning.goals.first().note)
        assertEquals(listOf("减脂 到 70kg", "Bench 100kg"), planning.activeGoals.map { it.title })
        assertEquals("70kg", planning.goal("cut-70")?.target)
        assertEquals(LocalDate.parse("2026-12-20"), planning.latestDay)
    }

    @Test fun calendarDaysSeparateCompletedPlannedAndGoalDeadlines() {
        val planning = VaultPlanning.parse(schedule, goals, sdk)
        val workouts = mapOf(day("2026-12-08") to listOf("a"), day("2026-12-10") to listOf("b"))
        fun state(key: String) = planning.dayState(day(key), workouts)

        assertEquals(CalendarDayState(completed = true, planned = false, goalDeadline = false), state("2026-12-08"))
        assertEquals(CalendarDayState(completed = true, planned = true, goalDeadline = false), state("2026-12-10"))
        assertEquals(CalendarDayState(completed = false, planned = true, goalDeadline = false), state("2026-12-12"))
        assertFalse("skipped days are not planned", state("2026-12-14").planned)
        assertEquals(CalendarDayState(completed = false, planned = false, goalDeadline = true), state("2026-12-20"))
        assertFalse("archived goals are hidden", state("2026-12-21").goalDeadline)
        assertFalse(state("2026-12-01").hasPlan)
    }

    @Test fun upNextPrefersNextFileThenFallsBackToSchedule() {
        writePlanning()
        vault.create("next.md", "# Push\n\n## Exercises\n- Bench Press\n".bytes())
        val withNext = repo.snapshot(today)
        assertEquals("Push", withNext.upNext?.title)
        assertNull(withNext.scheduled)

        repo.removePlan(withNext.next!!)
        val scheduled = requireNotNull(repo.snapshot(today).upNext)
        assertEquals("schedule.md", scheduled.path)
        assertEquals("2026-12-10", scheduled.scheduleDate)
        assertEquals("腿部训练", scheduled.title)
        assertEquals("减脂 到 70kg", scheduled.goalTitle)
        assertEquals("2026-12-10", scheduled.plan.scheduled)
        assertEquals(listOf("Back Squat" to "5x5 @ 100kg", "Plank" to null),
            scheduled.plan.exercises.map { it.name to it.target })
    }

    @Test fun scheduledRoutineResolvesFromPrograms() {
        writePlanning()
        vault.create("programs/upper-day.md", "# Upper Day\n\n## Exercises\n- Bench Press | 3x8\n- Row\n".bytes())
        val snapshot = repo.snapshot(LocalDate.parse("2026-12-11"))
        val upper = requireNotNull(snapshot.upNext)
        assertEquals("Upper", upper.title)
        assertEquals(listOf("Bench Press", "Row"), upper.plan.exercises.map { it.name })
        assertEquals(upper, snapshot.sessions[day("2026-12-12")])
    }

    @Test fun finishingAScheduledWorkoutMarksTheDayCompleted() {
        writePlanning()
        val planned = requireNotNull(repo.snapshot(today).upNext)
        val workout = repo.start(planned.title, listOf(PlannedExercise("Back Squat", SetMode.Strength)), null, start,
            note = planned.plan.note, scheduleDate = planned.scheduleDate)
        assertEquals("2026-12-10", journal.let { it.save(workout); it.load(vault.id) }?.scheduleDate)

        repo.publish(repo.prepareFinish(lift(workout), start.plusSeconds(60)))

        val saved = VaultPlanning.parse(vault.read("schedule.md")!!.utf8(), "", sdk)
        assertEquals(listOf("2026-12-08", "2026-12-10", "2026-12-12", "2026-12-14"), saved.schedule.map { it.date })
        assertEquals(listOf(ScheduleStatusView.COMPLETED, ScheduleStatusView.COMPLETED, ScheduleStatusView.PLANNED,
            ScheduleStatusView.SKIPPED), saved.schedule.map { it.status })
        assertEquals(2, saved.schedule[1].exercises.size)
        assertEquals("cut-70", saved.schedule[1].goal)
        assertNull("Upper has no resolvable exercises yet", repo.snapshot(today).upNext)
    }

    @Test fun markCompletedLeavesUnplannedOrMissingFilesAlone() {
        assertNull(VaultPlanning.markCompleted(schedule, "2026-12-08", sdk))
        assertNull(VaultPlanning.markCompleted(schedule, "2027-01-01", sdk))
        assertFalse(repo.markScheduled("2026-12-10"))
        assertNull(vault.read("schedule.md"))
    }

    @Test fun filesWithErrorsStillShowWhatParsesButAreNeverRewritten() {
        val broken = """
            # Schedule

            ## 2026-02-30 Not a day
            status: planned

            ## 2026-12-10 Legs
            status: planned
            - Back Squat

            ## 2026-12-10 Legs again
            status: planned

        """.trimIndent()
        vault.create("schedule.md", broken.bytes())
        vault.create("goals.md", "# Goals\n\n## Bench\nstatus: active\ntarget_date: 2026-13-01\n".bytes())

        val planning = repo.snapshot(today).planning
        assertEquals(listOf("Legs", "Legs again"), planning.schedule.map { it.title })
        assertEquals(2, planning.days[day("2026-12-10")]?.planned?.size)
        assertEquals(listOf("Bench"), planning.goals.map { it.title })
        assertNull("an impossible deadline is dropped", planning.goals.first().targetDate)
        assertEquals(day("2026-12-10"), planning.latestDay)

        assertNull(VaultPlanning.markCompleted(broken, "2026-12-10", sdk))
        assertFalse(repo.markScheduled("2026-12-10"))
        assertEquals(broken, vault.read("schedule.md")!!.utf8())
    }

    @Test fun garbageOrHeadingOnlyFilesReadAsEmpty() {
        for (text in listOf("\n\n", "not a schedule\n", "# Schedule\n", "## \n## someday soon\n")) {
            val planning = VaultPlanning.parse(text, "", sdk)
            assertEquals(text, VaultPlanning(), planning)
            assertNull(planning.latestDay)
        }
        assertEquals(VaultPlanning(), VaultPlanning.parse("", "not goals\n# Goals\n", sdk))
        vault.create("schedule.md", "## 2026-12-10 Rest day\nstatus: planned\n".bytes())
        assertNull("a planned day with nothing to start is not Up Next", repo.snapshot(today).upNext)
    }

    @Test fun scheduleEditedDuringTheWorkoutKeepsItsOwnStatus() {
        writePlanning()
        val planned = requireNotNull(repo.snapshot(today).upNext)
        val workout = repo.start(planned.title, listOf(PlannedExercise("Back Squat", SetMode.Strength)), null, start,
            note = planned.plan.note, scheduleDate = planned.scheduleDate)
        val current = vault.read("schedule.md")!!
        val edited = schedule.replace("goal: cut-70\nstatus: planned", "goal: cut-70\nstatus: skipped")
        vault.replace("schedule.md", edited.bytes(), current.digest())

        val published = repo.publish(repo.prepareFinish(lift(workout), start.plusSeconds(60)))

        assertEquals(edited, vault.read("schedule.md")!!.utf8())
        assertNotNull(vault.read(published.entry.path))
    }

    @Test fun publishSurfacesScheduleCompletionFailureWhileKeepingSavedWorkout() {
        writePlanning()
        val failingStorage = object : VaultStorage by vault {
            override fun replace(path: String, bytes: ByteArray, expected: String) {
                if (path == VaultPlanning.SCHEDULE) throw IOException("schedule provider unavailable")
                vault.replace(path, bytes, expected)
            }
        }
        val failingRepo = VaultRepository(failingStorage, sdk, journal)
        val planned = requireNotNull(failingRepo.snapshot(today).upNext)
        val workout = failingRepo.start(planned.title, listOf(PlannedExercise("Back Squat", SetMode.Strength)), null, start,
            note = planned.plan.note, scheduleDate = planned.scheduleDate)

        val published = failingRepo.publish(failingRepo.prepareFinish(lift(workout), start.plusSeconds(60)))

        assertNotNull(vault.read(published.entry.path))
        assertTrue(published.scheduleUpdateFailure is IOException)
        assertEquals("schedule provider unavailable", published.scheduleUpdateFailure?.message)
    }

    @Test fun calendarStartCannotReplaceRestoredWorkout() {
        vault.create("schedule.md", "## 2026-12-10 Lift\n- Row | 3x8\n".bytes())
        val entry = repo.calendarPlans().single().plan
        val active = repo.start("Existing", emptyList(), null, start)
        journal.save(active)
        assertThrows(IllegalStateException::class.java) {
            repo.start(entry.title, emptyList(), null, start, scheduleDate = entry.scheduleDate,
                scheduleRevision = entry.digest, scheduleSource = ScheduleSource.Calendar)
        }
        assertEquals(active.id, journal.load(vault.id)?.id)
    }

    @Test fun ordinaryStartAllowsFreeTextWithoutPublishingOrRewritingIt() {
        val source = "## 2026-12-10 Lift\n- Row | 3x8\nignored line\n"
        vault.create("schedule.md", source.bytes())
        val entry = requireNotNull(repo.snapshot(today).upNext)
        val workout = repo.start(entry.title, listOf(PlannedExercise("Row", SetMode.Strength)), null, start,
            scheduleDate = entry.scheduleDate, scheduleRevision = entry.digest)
        assertEquals(entry.digest, workout.scheduleRevision)
        assertThrows(IllegalArgumentException::class.java) {
            repo.start(entry.title, emptyList(), null, start, scheduleDate = entry.scheduleDate,
                scheduleRevision = entry.digest, scheduleSource = ScheduleSource.Calendar)
        }
        assertThrows(IllegalArgumentException::class.java) { repo.calendarPlans() }
        assertFalse(repo.markScheduled(requireNotNull(entry.scheduleDate), entry.digest))
        assertEquals(source, vault.read("schedule.md")!!.utf8())
    }

    @Test fun calendarRejectsMissingOrPartialScheduleAndReplacementAtFinish() {
        assertThrows(IllegalArgumentException::class.java) { repo.calendarPlans() }
        val source = "## 2026-12-10 Lift\nid: original\n- Row | 3x8\n"
        val partial = (source + "ignored line\n").bytes()
        vault.create("schedule.md", partial)
        assertThrows(IllegalArgumentException::class.java) { repo.calendarPlans() }
        vault.replace("schedule.md", source.bytes(), partial.digest())
        val entry = repo.calendarPlans().single().plan
        val replacement = source.replace("original", "new").bytes()
        vault.replace("schedule.md", replacement, source.bytes().digest())
        assertFalse(repo.markScheduled(requireNotNull(entry.scheduleDate), entry.digest))
        assertArrayEquals(replacement, vault.read("schedule.md"))
    }

    private fun writePlanning() {
        vault.create("schedule.md", schedule.bytes())
        vault.create("goals.md", goals.bytes())
    }

    private fun day(key: String) = LocalDate.parse(key)

    private fun lift(workout: ActiveWorkout): ActiveWorkout {
        val first = workout.exercises[0].rows[0].id
        return editor.log(workout.updateInput(0, first) { it.copy(first = "50", second = "7") },
            0, first, WeightUnit.Kg, loggedAt = { start })
    }
}
