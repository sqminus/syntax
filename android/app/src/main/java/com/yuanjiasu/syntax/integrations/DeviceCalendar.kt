package com.yuanjiasu.syntax.integrations

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import com.yuanjiasu.syntax.R
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

internal interface CalendarRows {
    fun query(filter: String, args: Array<String>): List<Row>
    fun delete(row: Row, binding: EventBinding)
    fun write(row: Row?, binding: EventBinding, slot: CalendarSlot, notes: String): Long
    fun details(slot: CalendarSlot): List<String>
}

internal class ProviderRows(private val context: Context) : CalendarRows {
    private val resolver get() = context.contentResolver
    val allowed get() = listOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
        .all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    fun choices(): Map<Long, String> = buildMap {
        val columns = arrayOf(Calendars._ID, Calendars.CALENDAR_DISPLAY_NAME, Calendars.ACCOUNT_NAME)
        checkNotNull(resolver.query(Calendars.CONTENT_URI, columns,
            "${Calendars.CALENDAR_ACCESS_LEVEL} >= ? AND ${Calendars.SYNC_EVENTS}=1",
            arrayOf(Calendars.CAL_ACCESS_CONTRIBUTOR.toString()), null)).use { cursor ->
            while (cursor.moveToNext()) put(cursor.getLong(0), "${cursor.getString(1)} · ${cursor.getString(2)}")
        }
    }

    override fun query(filter: String, args: Array<String>): List<Row> {
        val columns = arrayOf(Events._ID, Events.DESCRIPTION, Events.DTSTART, Events.ALL_DAY, Events.TITLE,
            Events.DTEND, Events.EVENT_TIMEZONE, Events.RRULE, Events.CALENDAR_ID)
        return buildList {
            checkNotNull(resolver.query(Events.CONTENT_URI, columns, "($filter) AND ${Events.DELETED}=0", args, null))
                .use { cursor ->
                    while (cursor.moveToNext()) {
                        add(Row(cursor.getLong(0), cursor.getString(1).orEmpty(), cursor.getLong(2),
                            cursor.getInt(3) != 0, cursor.getString(4), cursor.getLong(5), cursor.getString(6),
                            cursor.getLong(8), !cursor.isNull(7)))
                    }
                }
        }
    }

    override fun delete(row: Row, binding: EventBinding) {
        check(resolver.delete(Events.CONTENT_URI, row.filter, row.args(binding)) == 1)
    }

    override fun details(slot: CalendarSlot) = buildList {
        if (slot.count > 0) add(context.getString(R.string.calendar_count, slot.count))
        slot.minutes?.let { add(context.getString(R.string.calendar_minutes, it)) }
    }

    override fun write(row: Row?, binding: EventBinding, slot: CalendarSlot, notes: String): Long {
        val values = ContentValues().apply {
            put(Events.TITLE, slot.title)
            put(Events.DESCRIPTION, notes)
            put(Events.DTSTART, slot.start)
            put(Events.DTEND, slot.end)
            put(Events.EVENT_TIMEZONE, slot.zone)
            put(Events.ALL_DAY, if (slot.allDay) 1 else 0)
        }
        if (row == null) {
            values.put(Events.CALENDAR_ID, binding.calendar)
            return ContentUris.parseId(checkNotNull(resolver.insert(Events.CONTENT_URI, values)))
        }
        check(resolver.update(Events.CONTENT_URI, values, row.filter, row.args(binding)) == 1)
        return row.id
    }
}

internal data class Row(val id: Long, val notes: String, val start: Long, val allDay: Boolean,
        val title: String?, val end: Long, val zone: String?, val calendar: Long, val recurring: Boolean) {
        val filter get() = "${Events._ID}=? AND ${Events.CALENDAR_ID}=? AND ${Events.DESCRIPTION}=? AND " +
            "${Events.DELETED}=0 AND ${Events.RRULE} IS NULL AND ${Events.DTSTART}=?"
        fun args(binding: EventBinding) = arrayOf(id.toString(), binding.calendar.toString(), notes, start.toString())
    }

internal class DeviceCalendar(private val rows: CalendarRows) : CalendarEvents {
    private fun owned(binding: EventBinding): Row? {
        val links = binding.ownershipLinks
        val descriptions = links.joinToString(" OR ") { "${Events.DESCRIPTION} LIKE ?" }
        val scope = "(${Events.CALENDAR_ID}=? AND ($descriptions))"
        val filter = if (binding.event == null) scope else "${Events._ID}=? OR $scope"
        val args = listOfNotNull(binding.event, binding.calendar).map { it.toString() } + links.map { "%$it%" }
        val candidates = rows.query(filter, args.toTypedArray())
        if (candidates.isEmpty()) return null
        check(candidates.size == 1)
        val row = candidates.single()
        check(!row.recurring && row.calendar == binding.calendar && row.notes.lines().count { it in links } == 1)
        return row
    }

    override fun ownedToken(binding: EventBinding) = owned(binding)?.let { row ->
        startToken(row.notes.lines().single { it in binding.ownershipLinks })
    }

    override fun remove(binding: EventBinding, today: LocalDate) {
        val row = owned(binding) ?: return
        val zone = if (row.allDay) ZoneOffset.UTC else ZoneId.systemDefault()
        val cutoff = if (row.allDay) today.atStartOfDay(zone).toInstant().toEpochMilli() else System.currentTimeMillis()
        if (row.start < cutoff) return
        rows.delete(row, binding)
    }

    override fun save(binding: EventBinding, slot: CalendarSlot): Long {
        val notes = (rows.details(slot) + binding.link).joinToString("\n")
        val row = owned(binding)
        if (row != null && row == Row(row.id, notes, slot.start, slot.allDay, slot.title, slot.end,
                slot.zone, binding.calendar, false)) return row.id
        return rows.write(row, binding, slot, notes)
    }
}
