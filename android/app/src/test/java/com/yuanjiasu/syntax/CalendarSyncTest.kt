package com.yuanjiasu.syntax.integrations

import com.yuanjiasu.syntax.sdk.PlanExercise
import com.yuanjiasu.syntax.sdk.PlanView
import com.yuanjiasu.syntax.sdk.ScheduleEntryRecord
import com.yuanjiasu.syntax.sdk.ScheduleStatusView
import com.yuanjiasu.syntax.vault.PlanEntry
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.*
import org.junit.Test

class CalendarSyncTest {
    private class SyntheticRows : CalendarRows {
        var row: Row? = null
        var writes = 0
        var denied = false
        var partial = false
        var extra: Row? = null
        override fun query(filter: String, args: Array<String>): List<Row> {
            if (denied) throw SecurityException()
            val byId = filter.startsWith("_id=? OR ")
            val calendar = args[if (byId) 1 else 0].toLong()
            val patterns = args.drop(if (byId) 2 else 1)
            val clauses = patterns.joinToString(" OR ") { "description LIKE ?" }
            assertEquals((if (byId) "_id=? OR " else "") + "(calendar_id=? AND ($clauses))", filter)
            return listOfNotNull(row, extra).filter { candidate ->
                (byId && candidate.id.toString() == args.first()) ||
                    (candidate.calendar == calendar && patterns.any { it.trim('%') in candidate.notes })
            }
        }
        override fun details(slot: CalendarSlot) = listOf("Exercises: ${slot.count}")
        override fun delete(row: Row, binding: EventBinding) { this.row = null }
        override fun write(row: Row?, binding: EventBinding, slot: CalendarSlot, notes: String): Long {
            writes++
            this.row = Row(row?.id ?: writes.toLong(), notes, slot.start, slot.allDay, slot.title, slot.end,
                slot.zone, binding.calendar, false)
            if (partial) error("Interrupted after insert")
            return requireNotNull(this.row).id
        }
    }

    private val today = LocalDate.parse("2027-03-14")
    private val zone = ZoneId.of("America/New_York")
    private val rows = SyntheticRows()
    private val provider = DeviceCalendar(rows)
    private var ledger = CalendarLedger(7)
    private var persisted = ""

    private fun plan(day: LocalDate = today, status: ScheduleStatusView = ScheduleStatusView.PLANNED,
        time: String? = null, id: String? = "opaque"): CalendarPlan {
        val exercises = listOf(PlanExercise("Row", "3x8"))
        val entry = ScheduleEntryRecord(day.toString(), "Lift", null, null, status, "private", exercises,
            emptyList(), id, time, null)
        return CalendarPlan(entry, PlanEntry("Lift", PlanView("Lift", "private", entry.date, exercises),
            "schedule.md", entry.toString(), entry.date))
    }

    private fun sync(vararg plans: CalendarPlan) {
        ledger.publish(plans.toList(), today, zone, provider) { persisted = ledger.encode() }
    }

    @Test fun retryAfterPartialInsertAndColdAndWarmResolution() {
        rows.partial = true
        assertThrows(IllegalStateException::class.java) { sync(plan()) }
        rows.partial = false
        ledger = CalendarLedger.decode(persisted)
        sync(plan())
        val binding = ledger.events.values.single()
        assertFalse(requireNotNull(rows.row).notes.contains("private"))
        assertEquals(1, rows.writes)
        val token = requireNotNull(startToken(binding.link))
        fun resolve(item: CalendarPlan) = ledger.resolve(token, listOf(item), today, provider)
        assertEquals("3x8", resolve(plan())?.plan?.exercises?.single()?.target)
        ledger = CalendarLedger.decode(persisted)
        assertEquals("Lift", resolve(plan())?.title)
        assertNull(CalendarLedger(7).resolve(token, listOf(plan()), today, provider))
        val moved = plan(today.plusDays(27), time = "07:30")
        assertNull(resolve(moved))
        sync(moved)
        assertEquals(moved.plan, resolve(moved))
        assertEquals(token, ledger.events.values.single().token)
        sync(plan(status = ScheduleStatusView.COMPLETED))
        assertEquals("✅ Lift", rows.row?.title)
        assertNull(resolve(plan(status = ScheduleStatusView.COMPLETED)))
        sync(plan(status = ScheduleStatusView.SKIPPED))
        assertNull(rows.row)
        assertNull(resolve(plan()))
    }

    @Test fun ownershipBeforeChangeOrDisableAndDeniedAccess() {
        sync(plan())
        val original = requireNotNull(rows.row)
        rows.denied = true
        assertThrows(SecurityException::class.java) { sync() }
        rows.denied = false
        rows.row = original.copy(notes = "unrelated")
        ledger.selected = 8
        assertThrows(IllegalStateException::class.java) { sync(plan()) }
        assertEquals("unrelated", rows.row?.notes)
        rows.row = original
        sync(plan())
        assertEquals(8L, rows.row?.calendar)
        ledger.selected = null
        sync()
        assertNull(rows.row)
    }

    @Test fun legacyReplacementRotatesLinkAcrossInterruptedSave() {
        val original = plan(id = null)
        sync(original)
        val old = ledger.events.values.single()
        val replacement = original.copy(entry = original.entry.copy(title = "Other"),
            plan = original.plan.copy(title = "Other", digest = "updated"))
        rows.partial = true
        assertThrows(IllegalStateException::class.java) { sync(replacement) }
        ledger = CalendarLedger.decode(persisted)
        rows.partial = false
        sync(replacement)
        val current = ledger.events.values.single()
        assertEquals(old.event, current.event)
        assertEquals(2, rows.writes)
        assertNull(ledger.resolve(old.token, listOf(replacement), today, provider))
        assertEquals(replacement.plan, ledger.resolve(current.token, listOf(replacement), today, provider))
    }

    @Test fun interruptedInitialPublishThenReplacement() = replaceAfterCrash(false)

    @Test fun interruptedReplacementThenAnotherReplacement() = replaceAfterCrash(true)

    private fun replaceAfterCrash(withPrior: Boolean) {
        val original = plan(id = null)
        fun legacy(title: String) = original.copy(entry = original.entry.copy(title = title),
            plan = original.plan.copy(title = title, digest = title))
        fun interrupt(item: CalendarPlan) {
            assertThrows(IllegalStateException::class.java) {
                ledger.publish(listOf(item), today, zone, provider) {
                    val binding = ledger.events.values.single()
                    if (binding.event != null && binding.pendingToken == null) error("Final write failed")
                    persisted = ledger.encode()
                }
            }
            ledger = CalendarLedger.decode(persisted)
        }
        if (withPrior) {
            sync(original)
            rows.denied = true
            assertThrows(SecurityException::class.java) { sync(legacy("Unwritten")) }
            rows.denied = false
            ledger = CalendarLedger.decode(persisted)
        }
        val prior = ledger.events.values.firstOrNull()?.token
        interrupt(legacy("Interrupted"))
        val row = requireNotNull(rows.row)
        val stale = requireNotNull(startToken(row.notes.lines().last()))
        val latest = legacy("Latest")
        interrupt(latest)
        val fresh = requireNotNull(startToken(requireNotNull(rows.row).notes.lines().last()))
        sync(latest)
        assertEquals(row.id, rows.row?.id)
        assertEquals(if (withPrior) 3 else 2, rows.writes)
        for (token in listOfNotNull(prior, stale)) {
            assertNull(ledger.resolve(token, listOf(latest), today, provider))
        }
        assertEquals(latest.plan, ledger.resolve(fresh, listOf(latest), today, provider))
    }

    @Test fun missingIdRecoversUniqueReinsertAfterLedgerFailure() {
        sync(plan())
        val old = persisted
        rows.row = null
        ledger.publish(listOf(plan()), today, zone, provider) {}
        ledger = CalendarLedger.decode(old)
        sync(plan())
        assertEquals(2L, ledger.events.values.single().event)
        assertEquals(2, rows.writes)
        val row = requireNotNull(rows.row)
        rows.extra = row.copy(id = 3)
        assertThrows(IllegalStateException::class.java) { sync(plan()) }
        rows.extra = null
        rows.row = row.copy(id = 3, notes = row.notes + "suffix")
        assertThrows(IllegalStateException::class.java) { sync(plan()) }
        rows.row = row.copy(calendar = 8)
        assertThrows(IllegalStateException::class.java) { sync(plan()) }
        assertEquals(2, rows.writes)
    }

    @Test fun overnightRefreshRetainsOnlyExistingEventUntilCompletion() {
        val late = plan(time = "23:30")
        val tomorrow = today.plusDays(1)
        fun refresh(item: CalendarPlan, day: LocalDate = tomorrow) {
            ledger.publish(listOf(item), day, zone, provider) { persisted = ledger.encode() }
        }
        refresh(late)
        assertNull(rows.row)
        sync(late)
        refresh(late)
        ledger = CalendarLedger.decode(persisted)
        refresh(plan(time = "23:30", status = ScheduleStatusView.COMPLETED))
        assertEquals("✅ Lift", rows.row?.title)
        refresh(late, tomorrow.plusDays(1))
        assertTrue(ledger.events.isEmpty())
    }

    @Test fun datesDuplicatesAndBadLinks() {
        val timed = plan(time = "02:30").slot(zone)
        assertEquals(Instant.parse("2027-03-14T07:30:00Z").toEpochMilli(), timed.start)
        assertEquals(3600000L, timed.end - timed.start)
        val legacy = plan(id = null)
        assertTrue(legacy.slot(zone).allDay)
        assertEquals("UTC", legacy.slot(zone).zone)
        assertThrows(IllegalArgumentException::class.java) { sync(legacy, legacy) }
        sync(plan(today.plusDays(28)))
        assertNull(rows.row)
        val link = EventBinding(8).link
        for (invalid in listOf(link.replace("https", "http"), link + "/a", link.replace("fitness", "fitness.foo"),
                calendarPrefix + "1-1-1-1-1", link.replace("start/", "start/?a"))) assertNull(startToken(invalid))
    }
}
